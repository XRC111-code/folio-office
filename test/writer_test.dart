import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:folio_office/model/text/text_document.dart';
import 'package:folio_office/ui/writer/writer_controller.dart';
import 'package:folio_office/ui/writer/writer_view.dart';

void main() {
  testWidgets('typing into a paragraph updates the document model', (tester) async {
    final doc = TextDocument.blank();
    final controller = WriterController(doc);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: WriterView(controller: controller)),
    ));
    await tester.pumpAndSettle();

    final first = find.byType(TextField).first;
    expect(first, findsOneWidget);
    await tester.tap(first);
    await tester.pump();
    await tester.enterText(first, 'Hello 世界');
    await tester.pumpAndSettle();

    expect(doc.plainText.contains('Hello 世界'), isTrue,
        reason: 'model text = "${doc.plainText}"');

    final paragraph = doc.blocks.first as ParagraphBlock;
    expect(paragraph.text, 'Hello 世界');

    // Bold the selection and make sure runs stay consistent with the text.
    final editor = controller.editorFor(paragraph);
    editor.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    controller.toggleBold();
    await tester.pumpAndSettle();
    expect(paragraph.text, 'Hello 世界');
    expect(paragraph.runs.first.format.bold, isTrue);
  });

  testWidgets('enter splits the paragraph instead of inserting a newline', (tester) async {
    final doc = TextDocument.blank();
    final controller = WriterController(doc);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: WriterView(controller: controller)),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'abc\ndef');
    await tester.pumpAndSettle();
    expect(doc.blocks.length, 2);
    expect(doc.blocks[0].plainText, 'abc');
    expect(doc.blocks[1].plainText, 'def');
  });

  testWidgets('undo restores text after typing', (tester) async {
    final doc = TextDocument.blank();
    final controller = WriterController(doc);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: WriterView(controller: controller)),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'abc');
    await tester.pumpAndSettle();
    controller.undo();
    await tester.pumpAndSettle();
    expect(doc.plainText.trim(), isEmpty);
  });
}
