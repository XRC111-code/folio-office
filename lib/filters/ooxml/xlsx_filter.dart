import 'dart:typed_data';

import 'package:xml/xml.dart';

import '../../core/document.dart';
import '../../core/filter.dart';
import '../../core/io/ooxml_package.dart';
import '../../model/sheet/cell_format.dart';
import '../../model/sheet/formula/formula_engine.dart';
import '../../model/sheet/formula/formula_parser.dart';
import '../../model/sheet/workbook.dart';
import 'docx_filter.dart' show esc, colorHex;

/// XLSX (SpreadsheetML) import/export filter.
class XlsxFilter extends OfficeFilter {
  @override
  OfficeFormat get format => const OfficeFormat(
        id: 'ooxml.xlsx',
        name: 'Excel 工作簿',
        extension: 'xlsx',
        mime: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        kind: DocKind.sheet,
        description: 'Office Open XML 电子表格',
      );

  @override
  int match(FileProbe probe) {
    var score = super.match(probe);
    if (probe.extension == 'xlsx') score += 10;
    return score;
  }

  // ---------------------------------------------------------------------------
  // Import
  // ---------------------------------------------------------------------------

  @override
  Future<OfficeDocument> importDocument(FileProbe probe) async {
    final pkg = probe.package;
    if (pkg == null) throw const FormatException('文件不是有效的 OOXML 包');
    final workbookXml = pkg.readXml('xl/workbook.xml');
    if (workbookXml == null) throw const FormatException('缺少 xl/workbook.xml');

    final shared = _readSharedStrings(pkg);
    final xfStyles = _readStyles(pkg);

    final rels = pkg.readXml('xl/_rels/workbook.xml.rels');
    final relTargets = <String, String>{};
    if (rels != null) {
      for (final rel in rels.rootElement.children.whereType<XmlElement>()) {
        if (rel.name.local != 'Relationship') continue;
        final id = rel.getAttribute('Id');
        final target = rel.getAttribute('Target');
        if (id != null && target != null) relTargets[id] = target;
      }
    }

    final workbook = Workbook(title: probe.baseName);
    workbook.sheets.clear();

    final activeTab = _findAttr(workbookXml.rootElement, 'activeTab') ?? '0';
    var index = 0;
    for (final sheetEl in workbookXml.rootElement.descendants.whereType<XmlElement>()) {
      if (sheetEl.name.local != 'sheet') continue;
      final name = _attr(sheetEl, 'name') ?? 'Sheet${index + 1}';
      final rId = _attr(sheetEl, 'id');
      var target = rId == null ? null : relTargets[rId];
      if (target == null) {
        target = 'worksheets/sheet${index + 1}.xml';
      }
      final path = _resolvePath('xl/', target);
      final sheet = Sheet(id: 's${index + 1}', name: name);
      final sheetXml = pkg.readXml(path);
      if (sheetXml != null) _readSheet(sheetXml, sheet, shared, xfStyles);
      workbook.sheets.add(sheet);
      index++;
    }
    if (workbook.sheets.isEmpty) workbook.sheets.add(Sheet(id: 's1', name: 'Sheet1'));
    workbook.activeIndex = int.tryParse(activeTab) ?? 0;
    workbook.recalculate();
    workbook.clearHistory();
    return workbook;
  }

  String _resolvePath(String base, String target) {
    if (target.startsWith('/')) return target.substring(1);
    final parts = <String>[];
    for (final segment in (base + target).split('/')) {
      if (segment == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else if (segment.isNotEmpty && segment != '.') {
        parts.add(segment);
      }
    }
    return parts.join('/');
  }

  List<String> _readSharedStrings(OoxmlPackage pkg) {
    final result = <String>[];
    final doc = pkg.readXml('xl/sharedStrings.xml');
    if (doc == null) return result;
    for (final si in doc.rootElement.children.whereType<XmlElement>()) {
      if (si.name.local != 'si') continue;
      final buffer = StringBuffer();
      for (final t in si.descendants.whereType<XmlElement>()) {
        if (t.name.local == 't') buffer.write(t.innerText);
      }
      result.add(buffer.toString());
    }
    return result;
  }

  List<CellStyle> _readStyles(OoxmlPackage pkg) {
    final doc = pkg.readXml('xl/styles.xml');
    if (doc == null) return [CellStyle.empty];
    final root = doc.rootElement;

    final customFormats = <int, String>{};
    final numFmts = _child(root, 'numFmts');
    if (numFmts != null) {
      for (final f in numFmts.children.whereType<XmlElement>()) {
        final id = int.tryParse(_attr(f, 'numFmtId') ?? '');
        final code = _attr(f, 'formatCode');
        if (id != null && code != null) customFormats[id] = code;
      }
    }

    final fonts = <_FontInfo>[];
    final fontsEl = _child(root, 'fonts');
    if (fontsEl != null) {
      for (final font in fontsEl.children.whereType<XmlElement>()) {
        if (font.name.local != 'font') continue;
        final b = _child(font, 'b');
        final i = _child(font, 'i');
        final u = _child(font, 'u');
        final strike = _child(font, 'strike');
        final color = _child(font, 'color');
        final sz = _child(font, 'sz');
        final name = _child(font, 'name');
        fonts.add(_FontInfo(
          bold: b != null,
          italic: i != null,
          underline: u != null,
          strike: strike != null,
          color: _rgb(color == null ? null : _attr(color, 'rgb')),
          size: double.tryParse(sz == null ? '' : (_attr(sz, 'val') ?? '')),
          family: name == null ? null : _attr(name, 'val'),
        ));
      }
    }

    final fills = <int?>[];
    final fillsEl = _child(root, 'fills');
    if (fillsEl != null) {
      for (final fill in fillsEl.children.whereType<XmlElement>()) {
        if (fill.name.local != 'fill') continue;
        final pattern = _child(fill, 'patternFill');
        if (pattern == null) {
          fills.add(null);
          continue;
        }
        final fg = _child(pattern, 'fgColor');
        fills.add(_rgb(fg == null ? null : (_attr(fg, 'rgb') ?? _attr(fg, 'theme'))));
      }
    }

    final borders = <int>[];
    final bordersEl = _child(root, 'borders');
    if (bordersEl != null) {
      for (final border in bordersEl.children.whereType<XmlElement>()) {
        if (border.name.local != 'border') continue;
        var flags = 0;
        if (_child(border, 'top')?.children.whereType<XmlElement>().isNotEmpty == true) flags |= 1;
        if (_child(border, 'right')?.children.whereType<XmlElement>().isNotEmpty == true) flags |= 2;
        if (_child(border, 'bottom')?.children.whereType<XmlElement>().isNotEmpty == true) flags |= 4;
        if (_child(border, 'left')?.children.whereType<XmlElement>().isNotEmpty == true) flags |= 8;
        borders.add(flags);
      }
    }

    final result = <CellStyle>[];
    final cellXfs = _child(root, 'cellXfs');
    if (cellXfs != null) {
      for (final xf in cellXfs.children.whereType<XmlElement>()) {
        if (xf.name.local != 'xf') continue;
        final fontId = int.tryParse(_attr(xf, 'fontId') ?? '0') ?? 0;
        final fillId = int.tryParse(_attr(xf, 'fillId') ?? '0') ?? 0;
        final borderId = int.tryParse(_attr(xf, 'borderId') ?? '0') ?? 0;
        final numFmtId = int.tryParse(_attr(xf, 'numFmtId') ?? '0') ?? 0;
        final font = fontId < fonts.length ? fonts[fontId] : const _FontInfo();
        final fill = fillId < fills.length ? fills[fillId] : null;
        final border = borderId < borders.length ? borders[borderId] : 0;
        final alignEl = _child(xf, 'alignment');
        var align = 0;
        var vAlign = 0;
        var wrap = false;
        if (alignEl != null) {
          final h = _attr(alignEl, 'horizontal');
          if (h == 'center' || h == 'centerContinuous') align = 1;
          if (h == 'right') align = 2;
          final v = _attr(alignEl, 'vertical');
          if (v == 'top') vAlign = 1;
          if (v == 'bottom') vAlign = 2;
          wrap = _attr(alignEl, 'wrapText') == '1';
        }
        result.add(CellStyle(
          bold: font.bold,
          italic: font.italic,
          underline: font.underline,
          strike: font.strike,
          fontFamily: font.family,
          fontSize: font.size,
          color: font.color,
          fill: fill,
          align: align,
          verticalAlign: vAlign,
          wrap: wrap,
          numFmt: _mapNumberFormat(numFmtId, customFormats[numFmtId]),
          borderFlags: border,
          borderColor: 0xFFBFC8D6,
        ));
      }
    }
    if (result.isEmpty) result.add(CellStyle.empty);
    return result;
  }

  int _mapNumberFormat(int id, String? custom) {
    final code = custom ?? _builtinFormatCode(id);
    if (code == null) return NumFmt.general;
    final lower = code.toLowerCase();
    if (lower.contains('%')) return NumFmt.percent;
    if (code.contains('¥') || code.contains('￥') || lower.contains(r'$')) {
      return lower.contains('_(') || lower.contains('[') ? NumFmt.accounting : NumFmt.currency;
    }
    if (lower.contains('yy') || lower.contains('mm-dd') || lower.contains('m/d')) return NumFmt.date;
    if (lower.contains('h:') || lower.contains('hh')) return NumFmt.time;
    if (lower.contains('e+')) return NumFmt.scientific;
    if (lower.contains('@')) return NumFmt.text;
    if (lower.contains('#,##0.00') || lower.contains('0.00')) return NumFmt.number;
    if (lower.contains('#,##0')) return NumFmt.integer;
    return NumFmt.general;
  }

  String? _builtinFormatCode(int id) {
    const codes = <int, String>{
      1: '0',
      2: '0.00',
      3: '#,##0',
      4: '#,##0.00',
      9: '0%',
      10: '0.00%',
      11: '0.00E+00',
      14: 'yyyy-mm-dd',
      15: 'd-mmm-yy',
      16: 'd-mmm',
      17: 'mmm-yy',
      18: 'h:mm AM/PM',
      19: 'h:mm:ss AM/PM',
      20: 'h:mm',
      21: 'h:mm:ss',
      22: 'yyyy-mm-dd h:mm',
      37: '#,##0 ;(#,##0)',
      38: '#,##0 ;[Red](#,##0)',
      39: '#,##0.00;(#,##0.00)',
      40: '#,##0.00;[Red](#,##0.00)',
      49: '@',
    };
    return codes[id];
  }

  void _readSheet(XmlDocument doc, Sheet sheet, List<String> shared, List<CellStyle> styles) {
    final root = doc.rootElement;
    var nextRow = 0;

    for (final node in root.descendants.whereType<XmlElement>()) {
      switch (node.name.local) {
        case 'cols':
          for (final col in node.children.whereType<XmlElement>()) {
            if (col.name.local != 'col') continue;
            final min = int.tryParse(_attr(col, 'min') ?? '') ?? 1;
            final max = int.tryParse(_attr(col, 'max') ?? '') ?? min;
            final width = double.tryParse(_attr(col, 'width') ?? '');
            if (width == null) continue;
            final px = width * 7 + 5;
            for (var c = min; c <= max && c <= 200; c++) {
              sheet.colWidths[c - 1] = px.clamp(24, 800) as double;
            }
          }
          break;
        case 'sheetData':
          for (final row in node.children.whereType<XmlElement>()) {
            if (row.name.local != 'row') continue;
            final rowIndex = int.tryParse(_attr(row, 'r') ?? '') ?? (nextRow + 1);
            nextRow = rowIndex;
            final height = double.tryParse(_attr(row, 'ht') ?? '');
            if (height != null && height > 0) {
              sheet.rowHeights[rowIndex - 1] = (height * 96 / 72).clamp(12, 400) as double;
            }
            var nextCol = 0;
            for (final c in row.children.whereType<XmlElement>()) {
              if (c.name.local != 'c') continue;
              final ref = _attr(c, 'r');
              final coords = ref == null ? null : CellRef.decode(ref);
              final col = coords == null ? nextCol : coords[0];
              final rowIdx = coords == null ? rowIndex - 1 : coords[1];
              nextCol = col + 1;
              final type = _attr(c, 't') ?? 'n';
              final styleIndex = int.tryParse(_attr(c, 's') ?? '0') ?? 0;
              final formulaEl = _child(c, 'f');
              final valueEl = _child(c, 'v');
              final valueText = valueEl?.innerText ?? '';

              String text;
              Object? value;
              if (formulaEl != null && formulaEl.innerText.trim().isNotEmpty) {
                text = '=${formulaEl.innerText}';
                value = FormulaEvaluator.parseLiteral(valueText);
              } else {
                switch (type) {
                  case 's':
                    final idx = int.tryParse(valueText);
                    text = (idx != null && idx >= 0 && idx < shared.length) ? shared[idx] : '';
                    value = text;
                    break;
                  case 'inlineStr':
                    final buffer = StringBuffer();
                    for (final t in c.descendants.whereType<XmlElement>()) {
                      if (t.name.local == 't') buffer.write(t.innerText);
                    }
                    text = buffer.toString();
                    value = text;
                    break;
                  case 'str':
                    text = valueText;
                    value = text;
                    break;
                  case 'b':
                    final flag = valueText == '1' || valueText.toLowerCase() == 'true';
                    text = valueText;
                    value = flag;
                    break;
                  case 'e':
                    text = valueText;
                    value = FormulaError(valueText);
                    break;
                  default:
                    text = valueText;
                    value = FormulaEvaluator.parseLiteral(valueText);
                }
              }

              if (text.isEmpty && styleIndex == 0) continue;
              final cell = sheet.cell(col, rowIdx);
              cell.text = text;
              cell.value = value;
              if (styleIndex > 0 && styleIndex < styles.length) {
                cell.style = styles[styleIndex];
              }
            }
            if (rowIndex > sheet.rowCount) sheet.rowCount = rowIndex;
          }
          break;
        case 'mergeCell':
          final ref = _attr(node, 'ref');
          if (ref != null && ref.contains(':')) {
            final parts = ref.split(':');
            final a = CellRef.decode(parts[0]);
            final b = CellRef.decode(parts[1]);
            if (a != null && b != null) {
              sheet.merges.add(MergeRange(a[0], a[1], b[0], b[1]));
            }
          }
          break;
        case 'pane':
          sheet.frozenCols = int.tryParse(_attr(node, 'xSplit') ?? '0') ?? 0;
          sheet.frozenRows = int.tryParse(_attr(node, 'ySplit') ?? '0') ?? 0;
          break;
        default:
          break;
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Export
  // ---------------------------------------------------------------------------

  @override
  Future<Uint8List> exportDocument(OfficeDocument document) async {
    final workbook = document as Workbook;
    final writer = OoxmlWriter();
    final styleTable = _StyleTable();

    final sheetEntries = <Map<String, String>>[];
    for (var i = 0; i < workbook.sheets.length; i++) {
      final sheet = workbook.sheets[i];
      final name = 'xl/worksheets/sheet${i + 1}.xml';
      writer.addXmlPart(
        name,
        _sheetXml(sheet, styleTable),
        'application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml',
      );
      sheetEntries.add({
        'name': sheet.name,
        'sheetId': '${i + 1}',
        'rid': 'rId${i + 1}',
        'target': 'worksheets/sheet${i + 1}.xml',
        'path': name,
      });
    }

    writer.addXmlPart(
      'xl/workbook.xml',
      _workbookXml(workbook, sheetEntries),
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml',
    );
    writer.addXmlPart(
      'xl/styles.xml',
      _stylesXml(styleTable),
      'application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml',
    );
    writer.addXmlPart(
      'docProps/core.xml',
      _coreXml(workbook.title),
      'application/vnd.openxmlformats-package.core-properties+xml',
    );
    writer.addRelationships('_rels/.rels', [
      {
        'id': 'rId1',
        'type': 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument',
        'target': 'xl/workbook.xml',
      },
      {
        'id': 'rId2',
        'type': 'http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties',
        'target': 'docProps/core.xml',
      },
    ]);
    final rels = <Map<String, String>>[
      for (final entry in sheetEntries)
        {
          'id': entry['rid']!,
          'type': 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet',
          'target': entry['target']!,
        },
      {
        'id': 'rId${sheetEntries.length + 1}',
        'type': 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles',
        'target': 'styles.xml',
      },
    ];
    writer.addRelationships('xl/_rels/workbook.xml.rels', rels);
    return writer.encode();
  }

  String _workbookXml(Workbook workbook, List<Map<String, String>> entries) {
    final buffer = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">')
      ..write('<workbookPr/>')
      ..write('<bookViews><workbookView activeTab="${workbook.activeIndex}"/></bookViews>')
      ..write('<sheets>');
    for (final entry in entries) {
      buffer.write('<sheet name="${esc(entry['name']!)}" sheetId="${entry['sheetId']}" r:id="${entry['rid']}"/>');
    }
    buffer..write('</sheets>')..write('<calcPr calcId="191029" fullCalcOnLoad="1"/>')..write('</workbook>');
    return buffer.toString();
  }

  String _sheetXml(Sheet sheet, _StyleTable styles) {
    final buffer = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">');

    // Used range
    var maxRow = 0;
    var maxCol = 0;
    sheet.cells.forEach((row, cols) {
      if (cols.isNotEmpty && row + 1 > maxRow) maxRow = row + 1;
      cols.forEach((col, cell) {
        if (col + 1 > maxCol) maxCol = col + 1;
      });
    });
    buffer.write('<dimension ref="A1:${CellRef.encode(maxCol == 0 ? 0 : maxCol - 1, maxRow == 0 ? 0 : maxRow - 1)}"/>');

    buffer.write('<sheetViews><sheetView workbookViewId="0"');
    if (sheet.frozenRows > 0 || sheet.frozenCols > 0) {
      buffer.write('><pane');
      if (sheet.frozenCols > 0) buffer.write(' xSplit="${sheet.frozenCols}"');
      if (sheet.frozenRows > 0) buffer.write(' ySplit="${sheet.frozenRows}"');
      buffer.write(' topLeftCell="${CellRef.encode(sheet.frozenCols, sheet.frozenRows)}" '
          'activePane="bottomRight" state="frozen"/></sheetView>');
    } else {
      buffer.write('/>');
    }
    buffer.write('</sheetViews>');

    buffer.write('<sheetFormatPr defaultRowHeight="${(Sheet.defaultRowHeight * 0.75).toStringAsFixed(2)}"/>');

    if (sheet.colWidths.isNotEmpty) {
      buffer.write('<cols>');
      final keys = sheet.colWidths.keys.toList()..sort();
      for (final c in keys) {
        final width = ((sheet.colWidths[c]! - 5) / 7).clamp(4, 120);
        buffer.write('<col min="${c + 1}" max="${c + 1}" width="${width.toStringAsFixed(2)}" customWidth="1"/>');
      }
      buffer.write('</cols>');
    }

    buffer.write('<sheetData>');
    final rows = sheet.cells.keys.toList()..sort();
    for (final r in rows) {
      final cols = sheet.cells[r]!;
      if (cols.isEmpty) continue;
      final height = sheet.rowHeights[r];
      buffer.write('<row r="${r + 1}"');
      if (height != null) {
        buffer.write(' ht="${(height * 0.75).toStringAsFixed(2)}" customHeight="1"');
      }
      buffer.write('>');
      final colKeys = cols.keys.toList()..sort();
      for (final c in colKeys) {
        final cell = cols[c]!;
        _writeCell(buffer, cell, c, r, styles);
      }
      buffer.write('</row>');
    }
    buffer.write('</sheetData>');

    if (sheet.merges.isNotEmpty) {
      buffer.write('<mergeCells count="${sheet.merges.length}">');
      for (final m in sheet.merges) {
        buffer.write('<mergeCell ref="${CellRef.encode(m.col1, m.row1)}:${CellRef.encode(m.col2, m.row2)}"/>');
      }
      buffer.write('</mergeCells>');
    }
    buffer.write('<pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>');
    buffer.write('</worksheet>');
    return buffer.toString();
  }

  void _writeCell(StringBuffer buffer, Cell cell, int col, int row, _StyleTable styles) {
    final ref = CellRef.encode(col, row);
    final styleId = cell.style == CellStyle.empty ? 0 : styles.idFor(cell.style);
    if (cell.text.isEmpty) {
      if (styleId != 0) buffer.write('<c r="$ref" s="$styleId"/>');
      return;
    }
    if (cell.isFormula) {
      buffer.write('<c r="$ref" s="$styleId"><f>${esc(cell.formula)}</f>');
      final value = cell.value;
      if (value is num) {
        buffer.write('<v>${_numText(value)}</v>');
      } else if (value is bool) {
        buffer.write('<v>${value ? 1 : 0}</v>');
      } else if (value is String && value.isNotEmpty) {
        buffer.write('<v>${esc(value)}</v>');
      }
      buffer.write('</c>');
      return;
    }
    final value = cell.value ?? FormulaEvaluator.parseLiteral(cell.text);
    if (value is num) {
      buffer.write('<c r="$ref" s="$styleId"><v>${_numText(value)}</v></c>');
    } else if (value is bool) {
      buffer.write('<c r="$ref" s="$styleId" t="b"><v>${value ? 1 : 0}</v></c>');
    } else if (value is FormulaError) {
      buffer.write('<c r="$ref" s="$styleId" t="e"><v>${esc(value.code)}</v></c>');
    } else {
      buffer.write('<c r="$ref" s="$styleId" t="inlineStr"><is><t xml:space="preserve">'
          '${esc(value.toString())}</t></is></c>');
    }
  }

  String _numText(num value) {
    if (value is double && value == value.roundToDouble() && value.abs() < 1e15) {
      return value.round().toString();
    }
    return value.toString();
  }

  String _stylesXml(_StyleTable table) {
    final buffer = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
      ..write('<numFmts count="2">'
          '<numFmt numFmtId="164" formatCode="&quot;¥&quot;#,##0.00"/>'
          '<numFmt numFmtId="165" formatCode="&quot;￥&quot; #,##0.00"/>'
          '</numFmts>')
      ..write('<fonts count="${table.fonts.length}">');
    for (final font in table.fonts) {
      buffer.write('<font>');
      if (font.bold) buffer.write('<b/>');
      if (font.italic) buffer.write('<i/>');
      if (font.strike) buffer.write('<strike/>');
      if (font.underline) buffer.write('<u/>');
      buffer.write('<sz val="${(font.size ?? 11).toStringAsFixed(1)}"/>');
      if (font.color != null) buffer.write('<color rgb="FF${colorHex(font.color)}"/>');
      buffer.write('<name val="${esc(font.family ?? '等线')}"/><charset val="134"/></font>');
    }
    buffer.write('</fonts>');

    buffer.write('<fills count="${table.fills.length}">'
        '<fill><patternFill patternType="none"/></fill>'
        '<fill><patternFill patternType="gray125"/></fill>');
    for (final fill in table.fills) {
      buffer.write('<fill><patternFill patternType="solid">'
          '<fgColor rgb="FF${colorHex(fill)}"/><bgColor indexed="64"/>'
          '</patternFill></fill>');
    }
    buffer.write('</fills>');

    buffer.write('<borders count="${table.borders.length}">'
        '<border><left/><right/><top/><bottom/><diagonal/></border>');
    for (final flags in table.borders) {
      String side(String name, int bit) => flags & bit != 0
          ? '<$name style="thin"><color rgb="FFBFC8D6"/></$name>'
          : '<$name/>';
      buffer.write('<border>${side('left', 8)}${side('right', 2)}${side('top', 1)}'
          '${side('bottom', 4)}<diagonal/></border>');
    }
    buffer.write('</borders>');

    buffer.write('<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>');
    buffer.write('<cellXfs count="${table.xfs.length}">');
    for (final xf in table.xfs) {
      buffer.write('<xf numFmtId="${xf.numFmtId}" fontId="${xf.fontId}" fillId="${xf.fillId}" '
          'borderId="${xf.borderId}" xfId="0"');
      if (xf.numFmtId != 0) buffer.write(' applyNumberFormat="1"');
      if (xf.fontId != 0) buffer.write(' applyFont="1"');
      if (xf.fillId != 0) buffer.write(' applyFill="1"');
      if (xf.borderId != 0) buffer.write(' applyBorder="1"');
      if (xf.align != 0 || xf.wrap || xf.vAlign != 0) {
        buffer.write(' applyAlignment="1"><alignment');
        if (xf.align == 1) buffer.write(' horizontal="center"');
        if (xf.align == 2) buffer.write(' horizontal="right"');
        if (xf.vAlign == 1) buffer.write(' vertical="top"');
        if (xf.vAlign == 2) buffer.write(' vertical="bottom"');
        if (xf.wrap) buffer.write(' wrapText="1"');
        buffer.write('/></xf>');
      } else {
        buffer.write('/>');
      }
    }
    buffer.write('</cellXfs>');
    buffer.write('<cellStyles count="1"><cellStyle name="常规" xfId="0" builtinId="0"/></cellStyles>');
    buffer.write('</styleSheet>');
    return buffer.toString();
  }

  String _coreXml(String title) => '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
      'xmlns:dc="http://purl.org/dc/elements/1.1/">'
      '<dc:title>${esc(title)}</dc:title><dc:creator>Folio Office</dc:creator></cp:coreProperties>';

  // ---------------------------------------------------------------------------
  // XML helpers
  // ---------------------------------------------------------------------------

  static XmlElement? _child(XmlElement parent, String local) {
    for (final child in parent.children.whereType<XmlElement>()) {
      if (child.name.local == local) return child;
    }
    return null;
  }

  static String? _attr(XmlElement element, String local) {
    for (final attr in element.attributes) {
      if (attr.name.local == local) return attr.value;
    }
    return null;
  }

  static String? _findAttr(XmlElement root, String local) {
    for (final el in root.descendants.whereType<XmlElement>()) {
      final value = _attr(el, local);
      if (value != null) return value;
    }
    return null;
  }

  static int? _rgb(String? value) {
    if (value == null) return null;
    final hex = value.length == 8 ? value.substring(2) : value;
    if (!RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(hex)) return null;
    return 0xFF000000 | int.parse(hex, radix: 16);
  }
}

class _FontInfo {
  const _FontInfo({
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.color,
    this.size,
    this.family,
  });

  final bool bold;
  final bool italic;
  final bool underline;
  final bool strike;
  final int? color;
  final double? size;
  final String? family;
}

class _Xf {
  _Xf(this.numFmtId, this.fontId, this.fillId, this.borderId, this.align, this.vAlign, this.wrap);
  final int numFmtId;
  final int fontId;
  final int fillId;
  final int borderId;
  final int align;
  final int vAlign;
  final bool wrap;
}

/// Collects unique fonts / fills / borders / xf records while cells are
/// written, producing a compact `styles.xml` (this is the same dedupe strategy
/// LibreOffice uses for its export filters).
class _StyleTable {
  final List<_FontInfo> fonts = [
    const _FontInfo(bold: false, size: 11, family: '等线', color: 0xFF202124),
  ];
  final List<int> fills = [];
  final List<int> borders = [];
  final List<_Xf> xfs = [_Xf(0, 0, 0, 0, 0, 0, false)];

  int _numFmtId(CellStyle style) {
    switch (style.numFmt) {
      case NumFmt.number:
        return 4;
      case NumFmt.integer:
        return 3;
      case NumFmt.currency:
        return 164;
      case NumFmt.accounting:
        return 165;
      case NumFmt.percent:
        return 10;
      case NumFmt.date:
        return 14;
      case NumFmt.time:
        return 21;
      case NumFmt.scientific:
        return 11;
      case NumFmt.text:
        return 49;
      default:
        return 0;
    }
  }

  int idFor(CellStyle style) {
    final fontId = _fontId(style);
    final fillId = style.fill == null ? 0 : _fillId(style.fill!);
    final borderId = style.borderFlags == 0 ? 0 : _borderId(style.borderFlags);
    final numFmtId = _numFmtId(style);
    for (var i = 0; i < xfs.length; i++) {
      final xf = xfs[i];
      if (xf.numFmtId == numFmtId &&
          xf.fontId == fontId &&
          xf.fillId == fillId &&
          xf.borderId == borderId &&
          xf.align == style.align &&
          xf.vAlign == style.verticalAlign &&
          xf.wrap == style.wrap) {
        return i;
      }
    }
    xfs.add(_Xf(numFmtId, fontId, fillId, borderId, style.align, style.verticalAlign, style.wrap));
    return xfs.length - 1;
  }

  int _fontId(CellStyle style) {
    final info = _FontInfo(
      bold: style.bold,
      italic: style.italic,
      underline: style.underline,
      strike: style.strike,
      color: style.color ?? 0xFF202124,
      size: style.fontSize ?? 11,
      family: style.fontFamily ?? '等线',
    );
    for (var i = 0; i < fonts.length; i++) {
      final f = fonts[i];
      if (f.bold == info.bold &&
          f.italic == info.italic &&
          f.underline == info.underline &&
          f.strike == info.strike &&
          f.color == info.color &&
          f.size == info.size &&
          f.family == info.family) {
        return i;
      }
    }
    fonts.add(info);
    return fonts.length - 1;
  }

  int _fillId(int color) {
    final index = fills.indexOf(color);
    if (index >= 0) return index + 2;
    fills.add(color);
    return fills.length + 1;
  }

  int _borderId(int flags) {
    final index = borders.indexOf(flags);
    if (index >= 0) return index + 1;
    borders.add(flags);
    return borders.length;
  }
}
