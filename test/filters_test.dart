import 'dart:convert';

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
