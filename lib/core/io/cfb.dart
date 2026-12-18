import 'dart:convert';
import 'dart:typed_data';

/// Minimal reader for OLE2 Compound File Binary (CFB) containers, used by the
/// legacy Word / Excel / PowerPoint / WPS formats.
class CfbFile {
  CfbFile._(this._bytes, this._sectorSize, this._miniSectorSize, this._fat, this._miniFat,
      this._dirEntries, this._miniStream, this._rootEntry);

  final Uint8List _bytes;
  final int _sectorSize;
  final int _miniSectorSize;
  final List<int> _fat;
  final List<int> _miniFat;
  final List<_DirEntry> _dirEntries;
  final Uint8List _miniStream;
  final _DirEntry _rootEntry;

  static const _signature = <int>[0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1];

  static bool looksLikeCfb(Uint8List bytes) {
    if (bytes.length < 512) return false;
    for (var i = 0; i < 8; i++) {
      if (bytes[i] != _signature[i]) return false;
    }
    return true;
  }

  static CfbFile? tryParse(Uint8List bytes) {
    if (!looksLikeCfb(bytes)) return null;
    try {
      return CfbFile._parse(bytes);
    } catch (_) {
      return null;
    }
  }

  static CfbFile _parse(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final sectorShift = data.getUint16(30, Endian.little);
    final miniShift = data.getUint16(32, Endian.little);
    final sectorSize = 1 << sectorShift;
    final miniSectorSize = 1 << miniShift;
    final numFatSectors = data.getUint32(44, Endian.little);
    final firstDirSector = data.getUint32(48, Endian.little);
    final miniCutoff = data.getUint32(56, Endian.little);
    final firstMiniFat = data.getUint32(60, Endian.little);
    final numMiniFat = data.getUint32(64, Endian.little);
    final firstDifat = data.getUint32(68, Endian.little);
    final numDifat = data.getUint32(72, Endian.little);

    int sectorOffset(int sid) => (sid + 1) * sectorSize;

    // DIFAT -> list of FAT sector ids.
    final fatSectorIds = <int>[];
    for (var i = 0; i < 109; i++) {
      final v = data.getUint32(76 + i * 4, Endian.little);
      if (v < 0xFFFFFFFA) fatSectorIds.add(v);
    }
    var difatSector = firstDifat;
    var guard = 0;
    while (difatSector < 0xFFFFFFFA && guard++ < 10000) {
      final off = sectorOffset(difatSector);
      if (off + sectorSize > bytes.length) break;
      final entriesPerSector = sectorSize ~/ 4;
      for (var i = 0; i < entriesPerSector - 1; i++) {
        final v = data.getUint32(off + i * 4, Endian.little);
        if (v < 0xFFFFFFFA) fatSectorIds.add(v);
      }
      difatSector = data.getUint32(off + (entriesPerSector - 1) * 4, Endian.little);
    }
    if (fatSectorIds.length > numFatSectors && numFatSectors > 0) {
      fatSectorIds.removeRange(numFatSectors, fatSectorIds.length);
    }

    final fat = <int>[];
    final entriesPerFat = sectorSize ~/ 4;
    for (final sid in fatSectorIds) {
      final off = sectorOffset(sid);
      if (off + sectorSize > bytes.length) continue;
      for (var i = 0; i < entriesPerFat; i++) {
        fat.add(data.getUint32(off + i * 4, Endian.little));
      }
    }

    Uint8List readChain(int startSector, int size) {
      final out = <int>[];
      var sid = startSector;
      var seen = 0;
      while (sid < fat.length && seen++ < 100000) {
        final off = sectorOffset(sid);
        if (off >= bytes.length) break;
        final end = (off + sectorSize).clamp(0, bytes.length);
        for (var i = off; i < end; i++) {
          out.add(bytes[i]);
        }
        if (out.length >= size) break;
        final next = fat[sid];
        if (next >= 0xFFFFFFFA) break;
        sid = next;
      }
      return Uint8List.fromList(out.length > size ? out.sublist(0, size) : out);
    }

    // Directory entries.
    final dirBytes = <int>[];
    var dirSid = firstDirSector;
    var dirGuard = 0;
    while (dirSid < fat.length && dirGuard++ < 100000) {
      final off = sectorOffset(dirSid);
      if (off >= bytes.length) break;
      final end = (off + sectorSize).clamp(0, bytes.length);
      for (var i = off; i < end; i++) {
        dirBytes.add(bytes[i]);
      }
      final next = fat[dirSid];
      if (next >= 0xFFFFFFFA) break;
      dirSid = next;
    }
    final entries = <_DirEntry>[];
    for (var off = 0; off + 128 <= dirBytes.length; off += 128) {
      final nameLen = dirBytes[off + 64] | (dirBytes[off + 65] << 8);
      final type = dirBytes[off + 66];
      if (type == 0) continue;
      final nameUnits = <int>[];
      for (var i = 0; i < 64 && i < nameLen - 2; i += 2) {
        final cu = dirBytes[off + i] | (dirBytes[off + i + 1] << 8);
        if (cu == 0) break;
        nameUnits.add(cu);
      }
      final bd = ByteData.sublistView(Uint8List.fromList(dirBytes.sublist(off, off + 128)));
      final startSector = bd.getUint32(116, Endian.little);
      final sizeLo = bd.getUint32(120, Endian.little);
      final sizeHi = bd.getUint32(124, Endian.little);
      final size = sizeHi > 0 ? sizeHi * 0x100000000 + sizeLo : sizeLo;
      entries.add(_DirEntry(String.fromCharCodes(nameUnits), type, startSector, size));
    }
    if (entries.isEmpty) throw const FormatException('CFB directory is empty');
    final root = entries.firstWhere((e) => e.type == 5, orElse: () => entries.first);

    // Mini FAT.
    final miniFat = <int>[];
    var mfSid = firstMiniFat;
    var mfGuard = 0;
    while (mfSid < 0xFFFFFFFA && mfSid < fat.length && mfGuard++ < 100000) {
      final off = sectorOffset(mfSid);
      if (off + sectorSize > bytes.length) break;
      for (var i = 0; i < sectorSize ~/ 4; i++) {
        miniFat.add(data.getUint32(off + i * 4, Endian.little));
      }
      if (miniFat.length >= numMiniFat * (sectorSize ~/ 4) && numMiniFat > 0) break;
      final next = fat[mfSid];
      if (next >= 0xFFFFFFFA) break;
      mfSid = next;
    }

    final miniStream = root.size > 0 && root.startSector < 0xFFFFFFFA
        ? readChain(root.startSector, root.size)
        : Uint8List(0);

    return CfbFile._(
      bytes,
      sectorSize,
      miniSectorSize,
      fat,
      miniFat,
      entries,
      miniStream,
      root,
    ).._miniCutoff = miniCutoff;
  }

  int _miniCutoff = 4096;

  List<String> get streamNames => [
        for (final e in _dirEntries)
          if (e.type == 2) e.name,
      ];

  bool hasStream(String name) => _find(name) != null;

  _DirEntry? _find(String name) {
    final lower = name.toLowerCase();
    for (final e in _dirEntries) {
      if (e.type == 2 && e.name.toLowerCase() == lower) return e;
    }
    return null;
  }

  Uint8List? readStream(String name) {
    final e = _find(name);
    if (e == null) return null;
    if (e.size <= 0) return Uint8List(0);
    final mini = e.size < _miniCutoff;
    if (mini) {
      final fatCopy = _miniFat;
      final out = <int>[];
      var sid = e.startSector;
      var seen = 0;
      while (sid < fatCopy.length && seen++ < 200000) {
        final off = sid * _miniSectorSize;
        if (off >= _miniStream.length) break;
        final end = (off + _miniSectorSize).clamp(0, _miniStream.length);
        for (var i = off; i < end; i++) {
          out.add(_miniStream[i]);
        }
        if (out.length >= e.size) break;
        final next = fatCopy[sid];
        if (next >= 0xFFFFFFFA) break;
        sid = next;
      }
      return Uint8List.fromList(out.length > e.size ? out.sublist(0, e.size) : out);
    }
    final out = <int>[];
    var sid = e.startSector;
    var seen = 0;
    while (sid < _fat.length && seen++ < 200000) {
      final off = (sid + 1) * _sectorSize;
      if (off >= _bytes.length) break;
      final end = (off + _sectorSize).clamp(0, _bytes.length);
      for (var i = off; i < end; i++) {
        out.add(_bytes[i]);
      }
      if (out.length >= e.size) break;
      final next = _fat[sid];
      if (next >= 0xFFFFFFFA) break;
      sid = next;
    }
    return Uint8List.fromList(out.length > e.size ? out.sublist(0, e.size) : out);
  }

  /// Finds the first stream whose name matches any of [candidates]
  /// (case-insensitive).
  Uint8List? readFirst(List<String> candidates) {
    for (final c in candidates) {
      final s = readStream(c);
      if (s != null && s.isNotEmpty) return s;
    }
    return null;
  }

  /// Fallback text recovery for proprietary WPS containers: collects readable
  /// UTF-16LE / UTF-8 runs from every stream.
  List<String> recoverText() {
    final result = <String>[];
    const skip = <String>{
      'compobj',
      'ole',
      'data',
      'current user',
      'pictures',
      'summaryinformation',
      'documentsummaryinformation',
      '_comp_obj',
      'vbaproject',
      'objectpool',
    };
    for (final name in streamNames) {
      if (skip.contains(name.toLowerCase())) continue;
      final data = readStream(name);
      if (data == null || data.isEmpty) continue;
      result.addAll(_extractUtf16Runs(data));
    }
    return result;
  }

  static List<String> _extractUtf16Runs(Uint8List data) {
    final out = <String>[];
    final buffer = StringBuffer();
    void flush() {
      final s = buffer.toString().trim();
      if (s.length >= 2 && RegExp(r'[\u4e00-\u9fa5A-Za-z0-9]').hasMatch(s)) out.add(s);
      buffer.clear();
    }

    var i = 0;
    while (i + 1 < data.length) {
      final cu = data[i] | (data[i + 1] << 8);
      final printable = cu == 0x0D ||
          cu == 0x0A ||
          cu == 0x09 ||
          (cu >= 0x20 && cu < 0xD800) ||
          (cu > 0xDFFF && cu <= 0xFFFD);
      if (printable) {
        if (cu == 0x0D) {
          flush();
        } else if (cu == 0x0A || cu == 0x09) {
          buffer.write(' ');
        } else {
          buffer.writeCharCode(cu);
        }
        i += 2;
      } else {
        flush();
        i += 2;
      }
    }
    flush();
    return out;
  }
}

class _DirEntry {
  _DirEntry(this.name, this.type, this.startSector, this.size);
  final String name;
  final int type;
  final int startSector;
  final int size;
}

/// Helper for little-endian reads used by the legacy parsers.
class LegacyReader {
  LegacyReader(this.bytes);
  final Uint8List bytes;

  int u8(int offset) => offset >= 0 && offset < bytes.length ? bytes[offset] : 0;
  int u16(int offset) =>
      offset >= 0 && offset + 1 < bytes.length ? bytes[offset] | (bytes[offset + 1] << 8) : 0;
  int u32(int offset) => offset >= 0 && offset + 3 < bytes.length
      ? bytes[offset] | (bytes[offset + 1] << 8) | (bytes[offset + 2] << 16) | (bytes[offset + 3] << 24)
      : 0;
  int i32(int offset) => u32(offset).toSigned(32);
  double f64(int offset) {
    if (offset < 0 || offset + 8 > bytes.length) return 0;
    return ByteData.sublistView(bytes, offset, offset + 8).getFloat64(0, Endian.little);
  }

  String utf16(int offset, int codeUnits) {
    final units = <int>[];
    for (var i = 0; i < codeUnits; i++) {
      final p = offset + i * 2;
      if (p + 1 >= bytes.length) break;
      units.add(bytes[p] | (bytes[p + 1] << 8));
    }
    return String.fromCharCodes(units);
  }
}

/// Decodes a legacy single-byte / DBCS buffer, preferring UTF-8 then Latin-1.
String decodeLegacyBytes(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } catch (_) {
    return String.fromCharCodes(bytes);
  }
}
