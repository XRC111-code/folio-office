import 'dart:convert';
import 'dart:typed_data';

import '../../core/document.dart';
import '../../core/filter.dart';
import '../../model/sheet/workbook.dart';
import '../../model/slide/presentation.dart';
import '../../model/text/text_document.dart';

/// Plain text / CSV / HTML filters. These are the "simple" filters of the
/// suite, equivalent to LibreOffice's `TextFilter` and `CSVFilter`.
class CsvFilter extends OfficeFilter {
  @override
  OfficeFormat get format => const OfficeFormat(
        id: 'text.csv',
        name: 'CSV 文本',
        extension: 'csv',
        mime: 'text/csv',
        kind: DocKind.sheet,
        binary: false,
        description: '逗号分隔值，可用于与第三方系统交换数据',
      );

  @override
  Future<OfficeDocument> importDocument(FileProbe probe) async {
    final text = _decode(probe.bytes);
    final delimiter = _detectDelimiter(text);
    final rows = parseCsv(text, delimiter);
    final workbook = Workbook(title: probe.baseName);
    final sheet = workbook.sheets.first;
    sheet.name = 'Sheet1';
    for (var r = 0; r < rows.length; r++) {
      for (var c = 0; c < rows[r].length; c++) {
        final raw = rows[r][c];
        if (raw.isEmpty) continue;
        final cell = sheet.cell(c, r);
        cell.text = raw;
        cell.value = null;
      }
    }
    sheet.rowCount = rows.length + 20;
    sheet.colCount = (rows.fold<int>(0, (a, b) => b.length > a ? b.length : a)) + 2;
    workbook.recalculate();
    workbook.clearHistory();
    return workbook;
  }

  @override
  Future<Uint8List> exportDocument(OfficeDocument document) async {
    final workbook = document as Workbook;
    final sheet = workbook.activeSheet;
    var maxRow = 0;
    var maxCol = 0;
    sheet.cells.forEach((r, cols) {
      if (cols.isNotEmpty && r + 1 > maxRow) maxRow = r + 1;
      cols.forEach((c, _) {
        if (c + 1 > maxCol) maxCol = c + 1;
      });
    });
    final buffer = StringBuffer();
    for (var r = 0; r < maxRow; r++) {
      final values = <String>[];
      for (var c = 0; c < maxCol; c++) {
        final cell = sheet.cellOrNull(c, r);
        values.add(_quote(cell == null ? '' : _displayValue(cell)));
      }
      buffer.write(values.join(','));
      buffer.write('\r\n');
    }
    return Uint8List.fromList(utf8.encode(buffer.toString()));
  }

  String _displayValue(Cell cell) {
    if (cell.text.isEmpty) return '';
    if (cell.isFormula) {
      final v = cell.value;
      if (v == null) return '';
      if (v is double && v == v.roundToDouble()) return v.round().toString();
      return v.toString();
    }
    return cell.text;
  }

  String _quote(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n') || value.contains('\r')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  String _detectDelimiter(String text) {
    final sample = text.length > 4000 ? text.substring(0, 4000) : text;
    final counts = {
      ',': RegExp(',').allMatches(sample).length,
      ';': RegExp(';').allMatches(sample).length,
      '\t': RegExp('\t').allMatches(sample).length,
    };
    final sorted = counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return sorted.first.value == 0 ? ',' : sorted.first.key;
  }

  static String _decode(List<int> bytes) {
    var data = bytes;
    if (data.length >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF) {
      data = data.sublist(3);
    }
    return utf8.decode(data, allowMalformed: true);
  }
}

/// RFC 4180-ish CSV parser supporting quoted fields and embedded newlines.
List<List<String>> parseCsv(String text, String delimiter) {
  final rows = <List<String>>[];
  var row = <String>[];
  final buffer = StringBuffer();
  var inQuotes = false;
  var i = 0;
  while (i < text.length) {
    final ch = text[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          buffer.write('"');
          i += 2;
          continue;
        }
        inQuotes = false;
        i++;
        continue;
      }
      buffer.write(ch);
      i++;
      continue;
    }
    if (ch == '"') {
      inQuotes = true;
      i++;
      continue;
    }
    if (ch == delimiter) {
      row.add(buffer.toString());
      buffer.clear();
      i++;
      continue;
    }
    if (ch == '\r' || ch == '\n') {
      row.add(buffer.toString());
      buffer.clear();
      rows.add(row);
      row = <String>[];
      if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      i++;
      continue;
    }
    buffer.write(ch);
    i++;
  }
  if (buffer.isNotEmpty || row.isNotEmpty) {
    row.add(buffer.toString());
    rows.add(row);
  }
  return rows;
}

class TxtFilter extends OfficeFilter {
  @override
  OfficeFormat get format => const OfficeFormat(
        id: 'text.txt',
        name: '纯文本',
        extension: 'txt',
        mime: 'text/plain',
        kind: DocKind.text,
        binary: false,
        description: '无格式文本，按行拆分为段落',
      );

  @override
  Future<OfficeDocument> importDocument(FileProbe probe) async {
    var bytes = probe.bytes;
    if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
      bytes = bytes.sublist(3);
    }
    final text = utf8.decode(bytes, allowMalformed: true);
    final doc = TextDocument(title: probe.baseName);
    for (final line in text.split(RegExp(r'\r\n|\n|\r'))) {
      doc.blocks.add(ParagraphBlock(id: newBlockId(), text: line, spaceAfterPt: 0));
    }
    if (doc.blocks.isEmpty) doc.blocks.add(ParagraphBlock(id: newBlockId()));
    doc.clearHistory();
    return doc;
  }

  @override
  Future<Uint8List> exportDocument(OfficeDocument document) async {
    final doc = document as TextDocument;
    return Uint8List.fromList(utf8.encode(doc.plainText));
  }
}

class HtmlFilter extends OfficeFilter {
  @override
  OfficeFormat get format => const OfficeFormat(
        id: 'text.html',
        name: '网页文件',
        extension: 'html',
        mime: 'text/html',
        kind: DocKind.text,
        canImport: false,
        binary: false,
        description: '将文档导出为带样式的 HTML',
      );

  @override
  Future<OfficeDocument> importDocument(FileProbe probe) async {
    throw UnsupportedError('HTML 导入暂未支持');
  }

  @override
  Future<Uint8List> exportDocument(OfficeDocument document) async {
    final doc = document as TextDocument;
    final buffer = StringBuffer()
      ..write('<!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8">')
      ..write('<title>${_escape(doc.title)}</title><style>')
      ..write('body{font-family:"${doc.defaultFont}",-apple-system,"Segoe UI",sans-serif;'
          'max-width:820px;margin:48px auto;padding:0 24px;color:#1f2329;line-height:1.75;}')
      ..write('h1{font-size:28px;border-bottom:1px solid #e3e6eb;padding-bottom:12px;}')
      ..write('h2{font-size:21px;margin-top:32px;}h3{font-size:17px;}')
      ..write('blockquote{margin:16px 0;padding:8px 16px;border-left:3px solid #c9d3e0;background:#f7f9fc;color:#5b6470;}')
      ..write('table{border-collapse:collapse;width:100%;margin:16px 0;}td,th{border:1px solid #bfc8d6;padding:8px 10px;}')
      ..write('ul,ol{padding-left:24px;}')
      ..write('</style></head><body>');
    for (final block in doc.blocks) {
      if (block is TableBlock) {
        buffer.write('<table>');
        for (var i = 0; i < block.rows.length; i++) {
          buffer.write('<tr>');
          for (final cell in block.rows[i]) {
            final tag = i == 0 && block.headerRow ? 'th' : 'td';
            buffer.write('<$tag>${_escape(cell.text).replaceAll('\n', '<br>')}</$tag>');
          }
          buffer.write('</tr>');
        }
        buffer.write('</table>');
        continue;
      }
      if (block is! ParagraphBlock) continue;
      final tag = block.type == BlockType.heading1
          ? 'h1'
          : block.type == BlockType.heading2
              ? 'h2'
              : block.type == BlockType.heading3
                  ? 'h3'
                  : block.type == BlockType.quote
                      ? 'blockquote'
                      : block.type.isList
                          ? 'li'
                          : 'p';
      final style = StringBuffer();
      if (block.align == TextAlignKind.center) style.write('text-align:center;');
      if (block.align == TextAlignKind.right) style.write('text-align:right;');
      if (block.align == TextAlignKind.justify) style.write('text-align:justify;');
      if (block.indentLeftPt > 0) style.write('margin-left:${block.indentLeftPt}pt;');
      final styleAttr = style.isEmpty ? '' : ' style="$style"';
      if (block.type == BlockType.numbered) {
        buffer.write('<ol start="1"><li$styleAttr>${_inlineHtml(block, doc)}</li></ol>');
      } else if (block.type == BlockType.bullet) {
        buffer.write('<ul><li$styleAttr>${_inlineHtml(block, doc)}</li></ul>');
      } else {
        buffer.write('<$tag$styleAttr>${_inlineHtml(block, doc)}</$tag>');
      }
    }
    buffer.write('</body></html>');
    return Uint8List.fromList(utf8.encode(buffer.toString()));
  }

  String _inlineHtml(ParagraphBlock block, TextDocument doc) {
    final runs = densifyRuns(block);
    final buffer = StringBuffer();
    for (final run in runs) {
      final text = _escape(block.text.substring(run.start, run.end)).replaceAll('\n', '<br>');
      final style = StringBuffer();
      if (run.format.bold) style.write('font-weight:700;');
      if (run.format.italic) style.write('font-style:italic;');
      final decorations = <String>[];
      if (run.format.underline) decorations.add('underline');
      if (run.format.strike) decorations.add('line-through');
      if (decorations.isNotEmpty) style.write('text-decoration:${decorations.join(' ')};');
      if (run.format.color != null) {
        style.write('color:#${(run.format.color! & 0xFFFFFF).toRadixString(16).padLeft(6, '0')};');
      }
      if (run.format.fontSize != null) style.write('font-size:${run.format.fontSize}pt;');
      if (run.format.fontFamily != null) style.write('font-family:${run.format.fontFamily};');
      buffer.write(style.isEmpty ? text : '<span style="$style">$text</span>');
    }
    return buffer.toString();
  }

  String _escape(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}

/// Native JSON based document format, used for crash recovery and for
/// round-tripping documents that have not been saved as OOXML yet.
class FolioFilter extends OfficeFilter {
  @override
  OfficeFormat get format => const OfficeFormat(
        id: 'native.folio',
        name: 'Folio 文档',
        extension: 'folio',
        mime: 'application/vnd.folio.document+json',
        kind: DocKind.text,
        binary: false,
        description: '保留完整编辑状态的 JSON 原生格式',
      );

  @override
  int match(FileProbe probe) => probe.extension == 'folio' ? 100 : 0;

  @override
  Future<OfficeDocument> importDocument(FileProbe probe) async {
    final json = jsonDecode(utf8.decode(probe.bytes, allowMalformed: true)) as Map<String, dynamic>;
    final kind = json['kind'] as String?;
    OfficeDocument document;
    switch (kind) {
      case 'sheet':
        document = Workbook(title: probe.baseName)..applyJson(json);
        break;
      case 'slide':
        document = Presentation(title: probe.baseName)..applyJson(json);
        break;
      default:
        document = TextDocument(title: probe.baseName)..applyJson(json);
    }
    document.clearHistory();
    return document;
  }

  @override
  Future<Uint8List> exportDocument(OfficeDocument document) async {
    return Uint8List.fromList(utf8.encode(jsonEncode(document.toJson())));
  }
}
