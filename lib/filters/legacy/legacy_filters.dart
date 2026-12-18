import 'dart:typed_data';

import '../../core/document.dart';
import '../../core/filter.dart';
import '../../core/io/cfb.dart';
import '../../model/sheet/workbook.dart';
import '../../model/slide/presentation.dart';
import '../../model/text/text_document.dart';
import 'legacy_doc.dart';
import 'legacy_ppt.dart';
import 'legacy_xls.dart';

/// Read-only import filters for legacy binary Office and WPS formats
/// (.doc/.wps/.wpt, .xls/.et/.ett, .ppt/.dps/.dpt).
///
/// All of them share the OLE2 compound-file reader: the container is sniffed
/// for the standard Word / Excel / PowerPoint streams, and proprietary WPS
/// containers fall back to readable-text recovery. Export is intentionally
/// disabled — editing/saving a legacy file always goes through the modern
/// OOXML formats.
class LegacyFormatFilter extends OfficeFilter {
  LegacyFormatFilter({
    required OfficeFormat format,
    required this.expectedKind,
  }) : _format = format;

  final OfficeFormat _format;
  final DocKind expectedKind;

  @override
  OfficeFormat get format => _format;

  @override
  int match(FileProbe probe) {
    // Never steal a file that is actually OOXML (renamed .wps/.et/.dps).
    if (probe.isZip && probe.ooxmlFamily != null) return 0;
    var score = 0;
    if (probe.extension == _format.extension) score += 40;
    if (probe.isCfb) score += 50;
    return score;
  }

  @override
  Future<OfficeDocument> importDocument(FileProbe probe) async {
    final bytes = Uint8List.fromList(probe.bytes);
    final cfb = CfbFile.tryParse(bytes);
    if (cfb == null) {
      throw FormatException(
          '无法识别 ${probe.fileName}：旧版格式需要 OLE2 复合文档结构；如文件已损坏，请用 Office/WPS 另存为 docx/xlsx/pptx');
    }
    switch (expectedKind) {
      case DocKind.text:
        if (cfb.hasStream('WordDocument')) {
          return LegacyDocParser.parse(bytes, probe.baseName);
        }
        return _fallbackTextDocument(cfb, probe.baseName);
      case DocKind.sheet:
        if (cfb.hasStream('Workbook') || cfb.hasStream('Book')) {
          return LegacyXlsParser.parse(bytes, probe.baseName);
        }
        return _fallbackWorkbook(cfb, probe.baseName);
      case DocKind.slide:
        if (cfb.hasStream('PowerPoint Document')) {
          return LegacyPptParser.parse(bytes, probe.baseName);
        }
        return _fallbackPresentation(cfb, probe.baseName);
    }
  }

  TextDocument _fallbackTextDocument(CfbFile cfb, String title) {
    final lines = cfb.recoverText();
    final doc = TextDocument(title: title);
    doc.blocks.clear();
    for (final line in lines.take(1000)) {
      doc.blocks.add(ParagraphBlock(id: newBlockId(), text: line));
    }
    if (doc.blocks.isEmpty) doc.blocks.add(ParagraphBlock(id: newBlockId()));
    doc.clearHistory();
    return doc;
  }

  Workbook _fallbackWorkbook(CfbFile cfb, String title) {
    final book = Workbook(title: title);
    book.sheets.first.name = 'Sheet1';
    final sheet = book.sheets.first;
    final lines = cfb.recoverText();
    for (var r = 0; r < lines.length && r < 500; r++) {
      final parts = lines[r].split(RegExp(r'[\t,，;；]'));
      for (var c = 0; c < parts.length && c < 40; c++) {
        final text = parts[c].trim();
        if (text.isEmpty) continue;
        final cell = sheet.cell(c, r);
        cell.text = text;
        cell.value = text;
      }
    }
    book.recalculate();
    return book;
  }

  Presentation _fallbackPresentation(CfbFile cfb, String title) {
    final pres = Presentation(title: title);
    pres.slides.clear();
    final lines = cfb.recoverText();
    final slide = Slide(id: 'sl1', layout: SlideLayout.blank);
    final text = lines.take(20).join('\n');
    slide.shapes.add(SlideShape(
      id: 'sp1',
      kind: ShapeKind.text,
      x: 80,
      y: 80,
      width: 1120,
      height: 540,
      text: text.isEmpty ? '（空白演示文稿）' : text,
      fontSize: 20,
      anchor: 1,
      paragraphs: [
        SlideTextParagraph(
          runs: [
            SlideTextRun(
              text: text.isEmpty ? '（空白演示文稿）' : text,
              fontSize: 20,
              color: 0xFF1F2937,
            )
          ],
          lineSpacing: 1.3,
        ),
      ],
    ));
    pres.slides.add(slide);
    pres.selectedIndex = 0;
    pres.clearHistory();
    return pres;
  }

  @override
  Future<Uint8List> exportDocument(OfficeDocument document) async {
    throw UnsupportedError('旧版二进制格式仅支持导入，请另存为 docx / xlsx / pptx');
  }
}

List<LegacyFormatFilter> legacyFilters() => <LegacyFormatFilter>[
      LegacyFormatFilter(
        expectedKind: DocKind.text,
        format: const OfficeFormat(
          id: 'legacy.doc',
          name: 'Word 97-2003 文档',
          extension: 'doc',
          mime: 'application/msword',
          kind: DocKind.text,
          canExport: false,
          description: '旧版二进制 Word 文档（只读导入）',
        ),
      ),
      LegacyFormatFilter(
        expectedKind: DocKind.text,
        format: const OfficeFormat(
          id: 'legacy.wps',
          name: 'WPS 文字文档',
          extension: 'wps',
          mime: 'application/kswps',
          kind: DocKind.text,
          canExport: false,
          description: 'WPS Writer 文档（只读导入）',
        ),
      ),
      LegacyFormatFilter(
        expectedKind: DocKind.text,
        format: const OfficeFormat(
          id: 'legacy.wpt',
          name: 'WPS 文字模板',
          extension: 'wpt',
          mime: 'application/kswps',
          kind: DocKind.text,
          canExport: false,
          description: 'WPS Writer 模板（只读导入）',
        ),
      ),
      LegacyFormatFilter(
        expectedKind: DocKind.sheet,
        format: const OfficeFormat(
          id: 'legacy.xls',
          name: 'Excel 97-2003 工作簿',
          extension: 'xls',
          mime: 'application/vnd.ms-excel',
          kind: DocKind.sheet,
          canExport: false,
          description: '旧版二进制 Excel 工作簿（只读导入）',
        ),
      ),
      LegacyFormatFilter(
        expectedKind: DocKind.sheet,
        format: const OfficeFormat(
          id: 'legacy.et',
          name: 'WPS 表格',
          extension: 'et',
          mime: 'application/kset',
          kind: DocKind.sheet,
          canExport: false,
          description: 'WPS Spreadsheets 文档（只读导入）',
        ),
      ),
      LegacyFormatFilter(
        expectedKind: DocKind.sheet,
        format: const OfficeFormat(
          id: 'legacy.ett',
          name: 'WPS 表格模板',
          extension: 'ett',
          mime: 'application/kset',
          kind: DocKind.sheet,
          canExport: false,
          description: 'WPS Spreadsheets 模板（只读导入）',
        ),
      ),
      LegacyFormatFilter(
        expectedKind: DocKind.slide,
        format: const OfficeFormat(
          id: 'legacy.ppt',
          name: 'PowerPoint 97-2003 演示文稿',
          extension: 'ppt',
          mime: 'application/vnd.ms-powerpoint',
          kind: DocKind.slide,
          canExport: false,
          description: '旧版二进制 PowerPoint 演示文稿（只读导入）',
        ),
      ),
      LegacyFormatFilter(
        expectedKind: DocKind.slide,
        format: const OfficeFormat(
          id: 'legacy.dps',
          name: 'WPS 演示',
          extension: 'dps',
          mime: 'application/ksdps',
          kind: DocKind.slide,
          canExport: false,
          description: 'WPS Presentation 文档（只读导入）',
        ),
      ),
      LegacyFormatFilter(
        expectedKind: DocKind.slide,
        format: const OfficeFormat(
          id: 'legacy.dpt',
          name: 'WPS 演示模板',
          extension: 'dpt',
          mime: 'application/ksdps',
          kind: DocKind.slide,
          canExport: false,
          description: 'WPS Presentation 模板（只读导入）',
        ),
      ),
    ];
