import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:folio_office/core/document.dart';
import 'package:folio_office/core/filter.dart';
import 'package:folio_office/core/io/ooxml_package.dart';
import 'package:folio_office/filters/builtin_filters.dart';
import 'package:folio_office/model/sheet/workbook.dart';
import 'package:folio_office/model/slide/presentation.dart';
import 'package:folio_office/model/text/text_document.dart';

void main() {
  setUpAll(registerBuiltinFilters);

  test('docx survives an export/import round trip', () async {
    final doc = TextDocument.sample();
    final filter = FilterRegistry.instance.byId('ooxml.docx')!;
    final bytes = await filter.exportDocument(doc);
    final package = OoxmlPackage.decode(bytes);
    expect(package.hasPart('word/document.xml'), isTrue);
    expect(package.hasPart('[Content_Types].xml'), isTrue);

    final back = await filter.importDocument(FileProbe('roundtrip.docx', bytes));
    expect(back, isA<TextDocument>());
    final text = back as TextDocument;
    expect(text.blocks.length, doc.blocks.length);
    expect(text.plainText.contains('Folio Office'), isTrue);
    // Headings keep their style through the pStyle mapping.
    expect(text.blocks.whereType<ParagraphBlock>().any((b) => b.type == BlockType.heading1), isTrue);
  });

  test('xlsx keeps values, formulas and number formats', () async {
    final book = Workbook.sample();
    final filter = FilterRegistry.instance.byId('ooxml.xlsx')!;
    final bytes = await filter.exportDocument(book);
    final package = OoxmlPackage.decode(bytes);
    expect(package.partsMatching(RegExp(r'^xl/worksheets/')).length, greaterThan(0));

    final back = await filter.importDocument(FileProbe('roundtrip.xlsx', bytes)) as Workbook;
    expect(back.sheets.length, book.sheets.length);
    final sheet = back.sheets.first;
    expect(sheet.cells.isNotEmpty, isTrue);
    final formulas = <String>[];
    for (final row in sheet.cells.values) {
      for (final cell in row.values) {
        if (cell.formula.isNotEmpty) formulas.add(cell.formula);
      }
    }
    expect(formulas, isNotEmpty);
  });

  test('pptx keeps slides, text and shape geometry', () async {
    final deck = Presentation.sample();
    final filter = FilterRegistry.instance.byId('ooxml.pptx')!;
    final bytes = await filter.exportDocument(deck);
    final package = OoxmlPackage.decode(bytes);
    final slideXml = utf8.decode(package.readBytes('ppt/slides/slide1.xml')!);
    // spTree must be nested inside cSld, otherwise PowerPoint rejects the file.
    expect(slideXml.contains('<p:cSld>'), isTrue);
    expect(slideXml.indexOf('<p:spTree>') > slideXml.indexOf('<p:cSld>'), isTrue);
    expect(slideXml.indexOf('</p:cSld>') > slideXml.indexOf('<p:spTree>'), isTrue);

    final back = await filter.importDocument(FileProbe('roundtrip.pptx', bytes)) as Presentation;
    expect(back.slides.length, deck.slides.length);
    expect(back.slides.first.shapes.length, deck.slides.first.shapes.length);
    expect(back.slides.first.titleText, contains('Folio Office'));
  });

  test('csv export quotes separators and newlines', () async {
    final book = Workbook();
    final sheet = book.sheets.first;
    sheet.cell(0, 0).text = 'a,b';
    sheet.cell(0, 1).text = 'line1\nline2';
    final filter = FilterRegistry.instance.byId('text.csv')!;
    final bytes = await filter.exportDocument(book);
    final csv = utf8.decode(bytes);
    expect(csv.contains('"a,b"'), isTrue);
    expect(csv.contains('"line1\nline2"'), isTrue);
  });

  test('pptx keeps rich paragraphs, bullet levels, background and pictures', () async {
    final prs = Presentation(title: 'rich');
    prs.slides.clear();
    final slide = Slide(id: 's1', layout: SlideLayout.blank, background: 0xFF0F1E3D);
    final shape = SlideShape(
      id: 'sp1',
      kind: ShapeKind.text,
      x: 40,
      y: 60,
      width: 600,
      height: 300,
      paragraphs: [
        SlideTextParagraph(
          runs: [SlideTextRun(text: '第一层', fontSize: 32, bold: true, color: 0xFFFFFFFF)],
          bullet: true,
          indent: 36,
          spaceAfter: 6,
        ),
        SlideTextParagraph(
          runs: [SlideTextRun(text: '第二层', fontSize: 28, color: 0xFFDDDDDD)],
          bullet: true,
          bulletChar: '–',
          level: 1,
          indent: 78,
        ),
      ],
    );
    slide.shapes.add(shape);
    // 1x1 transparent PNG.
    slide.images.add(SlideImage(
      id: 'img1',
      bytes: Uint8List.fromList(base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==')),
      x: 400,
      y: 100,
      width: 64,
      height: 64,
    ));
    prs.slides.add(slide);
    final filter = FilterRegistry.instance.byId('ooxml.pptx')!;
    final bytes = await filter.exportDocument(prs);
    final back = await filter.importDocument(FileProbe('rich.pptx', bytes)) as Presentation;
    final s = back.slides.first;
    expect(s.background, 0xFF0F1E3D);
    expect(s.images.length, 1);
    final sp = s.shapes.firstWhere((e) => e.text.contains('第一层'));
    expect(sp.paragraphs, isNotNull);
    expect(sp.paragraphs!.length, 2);
    expect(sp.paragraphs![0].bullet, isTrue);
    expect(sp.paragraphs![0].spaceAfter, closeTo(6, 0.01));
    expect(sp.paragraphs![1].level, 1);
    expect(sp.paragraphs![1].bulletChar, '–');
    expect(sp.paragraphs![0].runs.first.bold, isTrue);
  });

  test('docx keeps header/footer, first-line indent and merged cells', () async {
    final doc = TextDocument(title: 'merge');
    doc.headerText = '页眉文本';
    doc.footerText = '页脚文本';
    doc.blocks.clear();
    doc.blocks.add(ParagraphBlock(
      id: 'p1',
      text: '正文首行缩进',
      firstLineIndentPt: 22,
      align: TextAlignKind.justify,
    ));
    doc.blocks.add(TableBlock(
      id: 't1',
      columnWidthsPt: [100, 100, 100],
      rows: [
        [TableCellData(text: '合并表头', colSpan: 2, fill: 0xFF1F4E79), TableCellData(text: '数值')],
        [TableCellData(text: 'A', rowSpan: 2), TableCellData(text: 'B'), TableCellData(text: 'C')],
        [TableCellData(text: '', covered: true), TableCellData(text: 'D'), TableCellData(text: 'E')],
      ],
    ));
    final filter = FilterRegistry.instance.byId('ooxml.docx')!;
    final bytes = await filter.exportDocument(doc);
    final back = await filter.importDocument(FileProbe('merge.docx', bytes)) as TextDocument;
    expect(back.headerText, '页眉文本');
    expect(back.footerText, contains('页脚文本'));
    final p = back.blocks.whereType<ParagraphBlock>().first;
    expect(p.firstLineIndentPt, closeTo(22, 0.01));
    expect(p.align, TextAlignKind.justify);
    final t = back.blocks.whereType<TableBlock>().first;
    expect(t.rows[0][0].colSpan, 2);
    expect(t.rows[0][0].fill, 0xFF1F4E79);
    expect(t.rows[1][0].rowSpan, 2);
    expect(t.rows[2][0].covered, isTrue);
  });

  test('pptx keeps gradients, shadows, alpha and rotation', () async {
    final prs = Presentation(title: 'fx');
    prs.slides.clear();
    final slide = Slide(
      id: 's1',
      layout: SlideLayout.blank,
      backgroundColors: [0xFF0B1B3A, 0xFF1D4E89],
      backgroundStops: [0, 1],
      backgroundAngle: 45,
    );
    slide.shapes.add(SlideShape(
      id: 'sp1',
      kind: ShapeKind.roundRect,
      x: 10,
      y: 20,
      width: 200,
      height: 100,
      gradientColors: [0x804F8BFF, 0xFF7B3FF2],
      gradientStops: [0, 1],
      gradientAngle: 90,
      shadowColor: 0x66000000,
      shadowBlur: 8,
      shadowDx: 4,
      shadowDy: 6,
      rotation: 12,
    ));
    prs.slides.add(slide);
    final filter = FilterRegistry.instance.byId('ooxml.pptx')!;
    final bytes = await filter.exportDocument(prs);
    final back = await filter.importDocument(FileProbe('fx.pptx', bytes)) as Presentation;
    final s = back.slides.first;
    expect(s.backgroundColors, isNotNull);
    expect(s.backgroundColors!.length, 2);
    expect(s.backgroundAngle, closeTo(45, 0.01));
    final sp = s.shapes.first;
    expect(sp.gradientColors, isNotNull);
    expect(sp.gradientColors!.length, 2);
    expect(sp.gradientColors!.first >> 24, 0x80);
    expect(sp.gradientAngle, closeTo(90, 0.01));
    expect(sp.shadowColor, isNotNull);
    expect(sp.shadowColor! >> 24, closeTo(0x66, 2));
    expect(sp.rotation, closeTo(12, 0.01));
  });

  test('docx keeps paragraph bottom border and repeating header rows', () async {
    final doc = TextDocument(title: 'border');
    doc.blocks.clear();
    doc.blocks.add(ParagraphBlock(
      id: 'p1',
      text: '带下边框的标题',
      bottomBorderColor: 0xFF4F81BD,
      bottomBorderWidthPt: 1,
      bottomBorderSpacePt: 2,
    ));
    doc.blocks.add(TableBlock(
      id: 't1',
      headerRowCount: 2,
      rows: [
        [TableCellData(text: 'A1'), TableCellData(text: 'B1')],
        [TableCellData(text: 'A2'), TableCellData(text: 'B2')],
        [TableCellData(text: '1'), TableCellData(text: '2')],
      ],
    ));
    final filter = FilterRegistry.instance.byId('ooxml.docx')!;
    final bytes = await filter.exportDocument(doc);
    final back = await filter.importDocument(FileProbe('border.docx', bytes)) as TextDocument;
    final p = back.blocks.whereType<ParagraphBlock>().first;
    expect(p.bottomBorderColor, 0xFF4F81BD);
    expect(p.bottomBorderWidthPt, closeTo(1, 0.01));
    final t = back.blocks.whereType<TableBlock>().first;
    expect(t.headerRowCount, 2);
  });

  test('pptx chart data survives an export/import round trip', () async {
    final prs = Presentation(title: 'chart');
    prs.slides.clear();
    final slide = Slide(id: 's1', layout: SlideLayout.blank);
    slide.charts.add(SlideChart(
      id: 'chart1',
      type: 'column',
      x: 40,
      y: 60,
      width: 600,
      height: 360,
      title: '季度营收',
      categories: ['Q1', 'Q2', 'Q3'],
      series: [
        SlideChartSeries(name: 'Folio', values: [12, 18, 25], color: 0xFF2F6FED),
        SlideChartSeries(name: '竞品', values: [10, 14, 19]),
      ],
    ));
    prs.slides.add(slide);
    final filter = FilterRegistry.instance.byId('ooxml.pptx')!;
    final bytes = await filter.exportDocument(prs);
    final back = await filter.importDocument(FileProbe('chart.pptx', bytes)) as Presentation;
    final charts = back.slides.first.charts;
    expect(charts.length, 1);
    final c = charts.first;
    expect(c.type, 'column');
    expect(c.title, '季度营收');
    expect(c.categories, ['Q1', 'Q2', 'Q3']);
    expect(c.series.length, 2);
    expect(c.series.first.name, 'Folio');
    expect(c.series.first.values, [12, 18, 25]);
    expect(c.series.first.color, 0xFF2F6FED);
  });

  test('legacy doc/xls/ppt and WPS extensions import', () async {
    final docBytes = File('test/fixtures/mini.doc').readAsBytesSync();
    final docFilter = FilterRegistry.instance.detect(FileProbe('mini.doc', docBytes));
    expect(docFilter?.format.id, 'legacy.doc');
    final doc = await docFilter!.importDocument(FileProbe('mini.doc', docBytes)) as TextDocument;
    expect(doc.plainText.contains('旧版文档测试'), isTrue);

    // A WPS container exposing the WordDocument stream opens via legacy.wps.
    final wpsFilter = FilterRegistry.instance.detect(FileProbe('mini.wps', docBytes));
    expect(wpsFilter?.format.id, 'legacy.wps');
    final wps = await wpsFilter!.importDocument(FileProbe('mini.wps', docBytes)) as TextDocument;
    expect(wps.plainText.contains('旧版文档测试'), isTrue);

    final xlsBytes = File('test/fixtures/mini.xls').readAsBytesSync();
    final xlsFilter = FilterRegistry.instance.detect(FileProbe('mini.xls', xlsBytes));
    expect(xlsFilter?.format.id, 'legacy.xls');
    final book = await xlsFilter!.importDocument(FileProbe('mini.xls', xlsBytes)) as Workbook;
    expect(book.sheets.first.name, '数据');
    expect(book.sheets.first.cellOrNull(0, 0)?.text, '名称');
    expect(book.sheets.first.cellOrNull(1, 1)?.text, '42');
    expect(FilterRegistry.instance.detect(FileProbe('mini.et', xlsBytes))?.format.id, 'legacy.et');

    final pptBytes = gzip.decode(File('test/fixtures/mini.ppt.gz').readAsBytesSync());
    final pptFilter = FilterRegistry.instance.detect(FileProbe('mini.ppt', pptBytes));
    expect(pptFilter?.format.id, 'legacy.ppt');
    final pres = await pptFilter!.importDocument(FileProbe('mini.ppt', pptBytes)) as Presentation;
    expect(pres.slides.length, 1);
    expect(pres.slides.first.shapes.any((s) => s.text.contains('旧版演示测试页')), isTrue);
    expect(FilterRegistry.instance.detect(FileProbe('mini.dps', pptBytes))?.format.id, 'legacy.dps');

    // OOXML content renamed to a WPS extension still routes to the OOXML filter.
    final docx = TextDocument.sample();
    final docxBytes =
        await FilterRegistry.instance.byId('ooxml.docx')!.exportDocument(docx);
    expect(FilterRegistry.instance.detect(FileProbe('renamed.wps', docxBytes))?.format.id,
        'ooxml.docx');
  });

  test('native folio format round trips every module', () async {
    final docs = <OfficeDocument>[
      TextDocument.sample(),
      Workbook.sample(),
      Presentation.sample(),
    ];
    final filter = FilterRegistry.instance.byId('native.folio')!;
    for (final doc in docs) {
      final bytes = await filter.exportDocument(doc);
      final back = await filter.importDocument(FileProbe('doc.folio', bytes));
      expect(back.kind, doc.kind);
    }
  });
}
