import 'dart:convert';
import 'dart:typed_data';

import '../../core/io/cfb.dart';
import '../../model/sheet/workbook.dart';

/// Excel 97-2003 / BIFF8 (.xls, and WPS .et when it carries a BIFF workbook
/// stream) importer: values, strings, numbers, RK, formulas (cached result),
/// shared strings, basic fonts/alignment, merges, column widths and heights.
class LegacyXlsParser {
  static Workbook parse(Uint8List bytes, String title) {
    final cfb = CfbFile.tryParse(bytes);
    if (cfb == null) throw const FormatException('不是有效的 OLE 复合文档');
    final stream = cfb.readFirst(const ['Workbook', 'Book']);
    if (stream == null) {
      throw const FormatException('不是 Excel 97-2003 工作簿（缺少 Workbook 流）');
    }
    final parser = _BiffParser(stream, title);
    return parser.parse();
  }
}

class _SheetInfo {
  _SheetInfo(this.name, this.offset);
  final String name;
  final int offset;
}

class _BiffParser {
  _BiffParser(this.data, this.title);

  final Uint8List data;
  final String title;
  final List<String> sst = <String>[];
  final List<_FontInfo> fonts = <_FontInfo>[];
  final List<_XfInfo> xfs = <_XfInfo>[];
  final Map<int, String> formats = <int, String>{};
  final List<_SheetInfo> sheets = <_SheetInfo>[];
  int _dateMode = 0;
  bool _biff8 = true;
  int _biff5 = 0;

  Workbook parse() {
    final r = LegacyReader(data);
    var pos = 0;
    while (pos + 4 <= data.length) {
      final id = r.u16(pos);
      final len = r.u16(pos + 2);
      final body = pos + 4;
      if (id == 0x0809) {
        // BOF
        final version = r.u16(body);
        _biff5 = version;
        _biff8 = version >= 0x0600;
      } else if (id == 0x002F) {
        throw const FormatException('该 XLS 文件已加密，暂不支持解密');
      } else if (id == 0x0085) {
        final off = r.u32(body);
        final cch = r.u8(body + 6);
        final flags = r.u8(body + 7);
        final name = _shortString(body + 8, cch, flags, _biff8);
        sheets.add(_SheetInfo(name.isEmpty ? 'Sheet${sheets.length + 1}' : name, off));
      } else if (id == 0x00FC) {
        final chunks = <Uint8List>[];
        var p = body;
        var nextPos = body + len;
        while (nextPos + 4 <= data.length && r.u16(nextPos) == 0x003C) {
          final clen = r.u16(nextPos + 2);
          chunks.add(Uint8List.sublistView(data, nextPos + 4, nextPos + 4 + clen));
          nextPos += 4 + clen;
        }
        _readSst(Uint8List.sublistView(data, body, body + len), chunks);
        pos = nextPos;
        continue;
      } else if (id == 0x0031) {
        fonts.add(_parseFont(r, body, len));
      } else if (id == 0x041E) {
        final ifmt = r.u16(body);
        final s = _unicodeString(body + 2, data.length);
        formats[ifmt] = s.value;
      } else if (id == 0x00E0) {
        xfs.add(_parseXf(r, body));
      } else if (id == 0x0092) {
        // Palette: default palette is used instead.
      } else if (id == 0x0022) {
        _dateMode = r.u16(body);
      } else if (id == 0x000A) {
        // EOF of globals
        break;
      }
      pos = body + len;
      if (len < 0) break;
    }

    final book = Workbook(title: title);
    book.sheets.clear();
    if (sheets.isEmpty) sheets.add(_SheetInfo('Sheet1', 0));
    for (var i = 0; i < sheets.length; i++) {
      final info = sheets[i];
      final sheet = Sheet(id: 's${i + 1}', name: info.name);
      _readSheet(sheet, info.offset);
      book.sheets.add(sheet);
    }
    book.activeIndex = 0;
    book.recalculate();
    return book;
  }

  _FontInfo _parseFont(LegacyReader r, int body, int len) {
    final height = r.u16(body);
    final grbit = r.u16(body + 2);
    final colorIndex = r.u16(body + 4);
    return _FontInfo(
      sizePt: height <= 0 ? 11 : height / 20,
      bold: (grbit & 1) != 0,
      italic: (grbit & 2) != 0,
      underline: (grbit & 4) != 0 || (grbit & 8) != 0,
      strike: (grbit & 8) != 0,
      color: _colorFromIndex(colorIndex),
    );
  }

  _XfInfo _parseXf(LegacyReader r, int body) {
    final fontIndex = r.u16(body);
    final fmtIndex = r.u16(body + 2);
    final alignByte = r.u8(body + 6);
    final horiz = alignByte & 0x07;
    final wrap = (alignByte & 0x08) != 0;
    final vertByte = r.u8(body + 7);
    final vert = vertByte & 0x07;
    return _XfInfo(
      fontIndex: fontIndex,
      fmtIndex: fmtIndex,
      horizontal: horiz,
      vertical: vert,
      wrap: wrap,
    );
  }

  CellStyle _styleFor(int xfIndex) {
    if (xfIndex < 0 || xfIndex >= xfs.length) return CellStyle.empty;
    final xf = xfs[xfIndex];
    final font = xf.fontIndex < fonts.length ? fonts[xf.fontIndex] : null;
    final align = xf.horizontal == 2
        ? 1
        : xf.horizontal == 3
            ? 2
            : 0;
    final vAlign = xf.vertical == 1 ? 1 : (xf.vertical == 2 ? 0 : 0);
    return CellStyle(
      bold: font?.bold ?? false,
      italic: font?.italic ?? false,
      underline: font?.underline ?? false,
      strike: font?.strike ?? false,
      fontFamily: font?.name,
      fontSize: font?.sizePt,
      color: font?.color,
      align: align,
      verticalAlign: vAlign,
      wrap: xf.wrap,
      numFmt: _numFmtId(xf.fmtIndex),
    );
  }

  int _numFmtId(int fmtIndex) {
    if (fmtIndex == 9 || fmtIndex == 10) return NumFmt.percent;
    if (fmtIndex >= 14 && fmtIndex <= 22) return NumFmt.date;
    if (fmtIndex == 1) return NumFmt.number;
    if (fmtIndex == 2 || fmtIndex == 3 || fmtIndex == 4) return NumFmt.integer;
    if (fmtIndex == 5 || fmtIndex == 6 || fmtIndex == 7) return NumFmt.currency;
    if (fmtIndex == 8) return NumFmt.currency;
    if (fmtIndex == 11) return NumFmt.scientific;
    if (fmtIndex == 49) return NumFmt.text;
    final custom = formats[fmtIndex] ?? '';
    if (custom.contains('%')) return NumFmt.percent;
    if (custom.contains('yy') || custom.contains('mm')) return NumFmt.date;
    if (custom.contains('0.00')) return NumFmt.number;
    return NumFmt.general;
  }

  void _readSst(Uint8List first, List<Uint8List> continues) {
    final cursor = _ChunkCursor([first, ...continues]);
    if (cursor.total < 8) return;
    cursor.readU32(); // total
    final unique = cursor.readU32();
    for (var i = 0; i < unique && !cursor.done; i++) {
      sst.add(cursor.readString());
    }
  }

  void _readSheet(Sheet sheet, int offset) {
    final r = LegacyReader(data);
    var pos = offset;
    if (pos <= 0 || pos >= data.length) pos = 0;
    var guard = 0;
    Cell? pendingFormulaCell;
    while (pos + 4 <= data.length && guard++ < 5000000) {
      final id = r.u16(pos);
      final len = r.u16(pos + 2);
      final body = pos + 4;
      if (body + len > data.length) break;
      switch (id) {
        case 0x0809:
          break;
        case 0x000A:
          return;
        case 0x0200:
          final rows = r.u32(body);
          final cols = r.u16(body + 4);
          if (rows > 0) sheet.rowCount = rows < 100000 ? rows + 10 : 1000;
          if (cols > 0) sheet.colCount = cols < 256 ? cols + 2 : 256;
          break;
        case 0x00FD:
          // LABELSST
          final row = r.u16(body);
          final col = r.u16(body + 2);
          final xf = r.u16(body + 4);
          final idx = r.u32(body + 6);
          _putCell(sheet, col, row, idx < sst.length ? sst[idx] : '', _styleFor(xf));
          break;
        case 0x0204:
        case 0x00D6:
          // LABEL / RSTRING
          final row = r.u16(body);
          final col = r.u16(body + 2);
          final xf = r.u16(body + 4);
          final s = _unicodeString(body + 6, body + len);
          _putCell(sheet, col, row, s.value, _styleFor(xf));
          break;
        case 0x0203:
          // NUMBER
          final row = r.u16(body);
          final col = r.u16(body + 2);
          final xf = r.u16(body + 4);
          final v = r.f64(body + 6);
          final style = _styleFor(xf);
          _putCell(sheet, col, row, _formatNumber(v, style.numFmt), style);
          break;
        case 0x027E:
          // RK
          final row = r.u16(body);
          final col = r.u16(body + 2);
          final xf = r.u16(body + 4);
          final v = _rk(r.u32(body + 6));
          final style = _styleFor(xf);
          _putCell(sheet, col, row, _formatNumber(v, style.numFmt), style);
          break;
        case 0x00BD:
          // MULRK
          final row = r.u16(body);
          final colFirst = r.u16(body + 2);
          final count = (len - 6) ~/ 6;
          for (var i = 0; i < count; i++) {
            final p = body + 4 + i * 6;
            final xf = r.u16(p);
            final v = _rk(r.u32(p + 2));
            final style = _styleFor(xf);
            _putCell(sheet, colFirst + i, row, _formatNumber(v, style.numFmt), style);
          }
          break;
        case 0x0006:
          // FORMULA
          final row = r.u16(body);
          final col = r.u16(body + 2);
          final xf = r.u16(body + 4);
          final style = _styleFor(xf);
          final b6 = r.u8(body + 6);
          final b7 = r.u8(body + 7);
          if (b6 == 0xFF && b7 == 0xFF) {
            final type = r.u8(body);
            if (type == 0) {
              // string result arrives in the following STRING record
              pendingFormulaCell = _putCell(sheet, col, row, '', style);
            } else if (type == 1) {
              _putCell(sheet, col, row, r.u8(body + 2) != 0 ? 'TRUE' : 'FALSE', style);
            } else if (type == 2) {
              _putCell(sheet, col, row, _errorText(r.u8(body + 2)), style);
            } else {
              _putCell(sheet, col, row, '', style);
            }
          } else {
            final v = ByteData.sublistView(data, body + 6, body + 14).getFloat64(0, Endian.little);
            _putCell(sheet, col, row, _formatNumber(v, style.numFmt), style);
            pendingFormulaCell = null;
          }
          break;
        case 0x0207:
          // STRING (cached formula string result)
          if (pendingFormulaCell != null) {
            final s = _unicodeString(body, body + len);
            pendingFormulaCell.text = s.value;
            pendingFormulaCell = null;
          }
          break;
        case 0x0205:
          // BOOLERR
          final row = r.u16(body);
          final col = r.u16(body + 2);
          final xf = r.u16(body + 4);
          final val = r.u8(body + 6);
          final isErr = r.u8(body + 7) != 0;
          _putCell(sheet, col, row, isErr ? _errorText(val) : (val != 0 ? 'TRUE' : 'FALSE'),
              _styleFor(xf));
          break;
        case 0x00E5:
          // MERGEDCELLS
          final count = r.u16(body);
          for (var i = 0; i < count; i++) {
            final p = body + 2 + i * 8;
            if (p + 8 > body + len) break;
            final r1 = r.u16(p);
            final r2 = r.u16(p + 2);
            final c1 = r.u16(p + 4);
            final c2 = r.u16(p + 6);
            sheet.merges.add(MergeRange(c1, r1, c2, r2));
          }
          break;
        case 0x007D:
          // COLINFO
          final c1 = r.u16(body);
          final c2 = r.u16(body + 2);
          final w = r.u16(body + 4);
          final px = (w / 256 * 7 + 5).clamp(24.0, 400.0);
          for (var c = c1; c <= c2 && c < 256; c++) {
            sheet.colWidths[c] = px;
          }
          break;
        case 0x0208:
          // ROW
          final row = r.u16(body);
          final heightTwips = r.u16(body + 6);
          if (heightTwips > 0) {
            sheet.rowHeights[row] = (heightTwips / 20 * 96 / 72).clamp(12.0, 400.0);
          }
          break;
        default:
          break;
      }
      pos = body + len;
    }
  }

  Cell _putCell(Sheet sheet, int col, int row, String text, CellStyle style) {
    final cell = sheet.cellOrNull(col, row) ?? sheet.cell(col, row);
    cell.text = text;
    cell.style = style;
    cell.value = text;
    return cell;
  }

  static String _errorText(int code) {
    switch (code) {
      case 0x00:
        return '#NULL!';
      case 0x07:
        return '#DIV/0!';
      case 0x0F:
        return '#VALUE!';
      case 0x17:
        return '#REF!';
      case 0x1D:
        return '#NAME?';
      case 0x24:
        return '#NUM!';
      case 0x2A:
        return '#N/A';
      default:
        return '#ERR';
    }
  }

  static double _rk(int rk) {
    final div100 = (rk & 1) != 0;
    final isInt = (rk & 2) != 0;
    double value;
    if (isInt) {
      var v = (rk & 0xFFFFFFFC) >> 2;
      if (v >= 0x20000000) v -= 0x40000000;
      value = v.toDouble();
    } else {
      final bd = ByteData(8);
      bd.setUint32(0, rk & 0xFFFFFFFC, Endian.little);
      bd.setUint32(4, 0, Endian.little);
      value = bd.getFloat64(0, Endian.little);
    }
    return div100 ? value / 100 : value;
  }

  String _formatNumber(double v, int numFmt) {
    if (v.isNaN || v.isInfinite) return '';
    if (numFmt == NumFmt.percent) {
      return '${_trim(v * 100)}%';
    }
    if (numFmt == NumFmt.date) {
      // Excel serial date (1900 system, with the famous leap-year bug).
      final days = v.floor();
      if (_dateMode == 0 && days > 60) {
        final dt = DateTime(1899, 12, 30).add(Duration(days: days));
        final h = ((v - days) * 24).round();
        final frac = ((v - days) * 24 - h).abs() < 0.01;
        final base = '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
        return frac ? base : '$base ${h.toString().padLeft(2, '0')}:00';
      }
    }
    return _trim(v);
  }

  static String _trim(double v) {
    if ((v - v.roundToDouble()).abs() < 1e-9) return v.round().toString();
    var s = v.toStringAsFixed(4);
    s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    return s;
  }

  _UString _unicodeString(int offset, int limit) {
    final r = LegacyReader(data);
    if (!_biff8) {
      final cch = r.u8(offset);
      final bytes = <int>[];
      for (var i = 0; i < cch && offset + 1 + i < limit && offset + 1 + i < data.length; i++) {
        bytes.add(data[offset + 1 + i]);
      }
      return _UString(_decodeAnsi(bytes), offset + 1 + cch);
    }
    final cch = r.u16(offset);
    final flags = r.u8(offset + 2);
    var p = offset + 3;
    var rich = 0;
    var ext = 0;
    if ((flags & 0x08) != 0) {
      rich = r.u16(p);
      p += 2;
    }
    if ((flags & 0x04) != 0) {
      ext = r.u32(p);
      p += 4;
    }
    final high = (flags & 0x01) != 0;
    final units = <int>[];
    if (high) {
      for (var i = 0; i < cch; i++) {
        if (p + 1 >= limit || p + 1 >= data.length) break;
        units.add(data[p] | (data[p + 1] << 8));
        p += 2;
      }
    } else {
      for (var i = 0; i < cch; i++) {
        if (p >= limit || p >= data.length) break;
        units.add(data[p]);
        p++;
      }
    }
    p += rich * 4 + ext;
    return _UString(String.fromCharCodes(units), p);
  }

  String _shortString(int offset, int cch, int flags, bool biff8) {
    final r = LegacyReader(data);
    if (!biff8) {
      final bytes = <int>[];
      for (var i = 0; i < cch && offset + i < data.length; i++) {
        bytes.add(data[offset + i]);
      }
      return _decodeAnsi(bytes);
    }
    if ((flags & 0x01) != 0) {
      final units = <int>[];
      for (var i = 0; i < cch; i++) {
        final p = offset + i * 2;
        if (p + 1 >= data.length) break;
        units.add(data[p] | (data[p + 1] << 8));
      }
      return String.fromCharCodes(units);
    }
    return String.fromCharCodes(data.sublist(offset, (offset + cch).clamp(0, data.length)));
  }

  static String _decodeAnsi(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return String.fromCharCodes(bytes);
    }
  }
}

class _UString {
  _UString(this.value, this.next);
  final String value;
  final int next;
}

class _FontInfo {
  _FontInfo({
    required this.sizePt,
    required this.bold,
    required this.italic,
    required this.underline,
    required this.strike,
    this.name,
    this.color,
  });
  final double sizePt;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strike;
  final String? name;
  final int? color;
}

class _XfInfo {
  _XfInfo({
    required this.fontIndex,
    required this.fmtIndex,
    required this.horizontal,
    required this.vertical,
    required this.wrap,
  });
  final int fontIndex;
  final int fmtIndex;
  final int horizontal;
  final int vertical;
  final bool wrap;
}

class _ChunkCursor {
  _ChunkCursor(this.chunks);
  final List<Uint8List> chunks;
  int _ci = 0;
  int _pos = 0;

  bool get done => _ci >= chunks.length;

  int get total => chunks.fold<int>(0, (a, b) => a + b.length);

  void _ensure() {
    while (_ci < chunks.length && _pos >= chunks[_ci].length) {
      _ci++;
      _pos = 0;
    }
  }

  bool get atBoundary {
    _ensure();
    return _ci >= chunks.length || _pos >= chunks[_ci].length;
  }

  void nextChunk() {
    _ci++;
    _pos = 0;
  }

  int readU8() {
    _ensure();
    if (_ci >= chunks.length) return 0;
    return chunks[_ci][_pos++];
  }

  int readU16() => readU8() | (readU8() << 8);
  int readU32() => readU16() | (readU16() << 16);

  Uint8List readBytes(int n) {
    final out = <int>[];
    for (var i = 0; i < n; i++) {
      out.add(readU8());
    }
    return Uint8List.fromList(out);
  }

  String readString() {
    _ensure();
    if (_ci >= chunks.length) return '';
    final cch = readU16();
    final flags = readU8();
    var rich = 0;
    var ext = 0;
    if ((flags & 0x08) != 0) rich = readU16();
    if ((flags & 0x04) != 0) ext = readU32();
    var high = (flags & 0x01) != 0;
    final units = <int>[];
    for (var i = 0; i < cch; i++) {
      // A string may continue in the next CONTINUE record, which begins with
      // fresh option flags for the remaining characters.
      if (_pos >= chunks[_ci].length) {
        nextChunk();
        if (_ci >= chunks.length) break;
        final contFlags = readU8();
        high = (contFlags & 0x01) != 0;
      }
      if (high) {
        final lo = readU8();
        final hi = readU8();
        units.add(lo | (hi << 8));
      } else {
        units.add(readU8());
      }
    }
    readBytes(rich * 4 + ext);
    return String.fromCharCodes(units);
  }
}

int? _colorFromIndex(int index) {
  if (index == 0 || index == 0x40 || index == 0x41) return null;
  if (index == 8) return 0xFF000000;
  if (index == 9) return 0xFFFFFFFF;
  if (index == 10) return 0xFFFF0000;
  if (index == 11) return 0xFF00FF00;
  if (index == 12) return 0xFF0000FF;
  if (index == 13) return 0xFFFFFF00;
  if (index == 14) return 0xFFFF00FF;
  if (index == 15) return 0xFF00FFFF;
  if (index == 22) return 0xFFC0C0C0;
  // Standard BIFF8 palette tail (indices 8..63 are theme/legacy colours).
  const palette = <int>[
    0x000000, 0xFFFFFF, 0xFF0000, 0x00FF00, 0x0000FF, 0xFFFF00, 0xFF00FF, 0x00FFFF,
    0x800000, 0x008000, 0x000080, 0x808000, 0x800080, 0x008080, 0xC0C0C0, 0x808080,
    0x9999FF, 0x993366, 0xFFFFCC, 0xCCFFFF, 0x660066, 0xFF8080, 0x0066CC, 0xCCCCFF,
  ];
  if (index >= 8 && index - 8 < palette.length) {
    return 0xFF000000 | palette[index - 8];
  }
  // Indices 24..63 map to system colours without a fixed RGB; use black.
  return null;
}
