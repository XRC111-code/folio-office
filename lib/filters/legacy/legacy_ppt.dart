import 'dart:typed_data';

import '../../core/io/cfb.dart';
import '../../model/slide/presentation.dart';

/// PowerPoint 97-2003 (.ppt) / WPS Presentation (.dps) text importer.
///
/// Slides are rebuilt from the `SlideListWithText` records: the first text box
/// becomes the title and remaining boxes become bulleted body text. Escher
/// shape geometry (positions, colours, images) is not decoded yet.
class LegacyPptParser {
  static Presentation parse(Uint8List bytes, String title) {
    final cfb = CfbFile.tryParse(bytes);
    if (cfb == null) throw const FormatException('不是有效的 OLE 复合文档');
    final stream = cfb.readStream('PowerPoint Document');
    if (stream == null) {
      throw const FormatException('不是 PowerPoint 97-2003 演示文稿（缺少 PowerPoint Document 流）');
    }
    final slideTexts = <List<_TextBox>>[];
    final slideContainers = <List<_TextBox>>[];
    _collectSlideContainers(stream, 0, stream.length, slideContainers, 0);
    for (final slideBoxes in slideContainers) {
      final boxes = slideBoxes.where((b) => b.text.trim().isNotEmpty).toList();
      if (boxes.isEmpty) continue;
      slideTexts.add(boxes);
    }
    if (slideTexts.isEmpty) {
      // Older files keep text in the document-wide SlideListWithText.
      final lists = <_SlideList>[];
      _collectSlideLists(stream, 0, stream.length, lists, 0);
      lists.removeWhere((l) => l.items.isEmpty);
      _SlideList? best;
      for (final l in lists) {
        if (best == null || l.textCount > best.textCount) best = l;
      }
      if (best != null) {
        for (final slideBoxes in best.slides) {
          final boxes = slideBoxes.where((b) => b.text.trim().isNotEmpty).toList();
          if (boxes.isEmpty) continue;
          slideTexts.add(boxes);
        }
      }
    }

    final pres = Presentation(title: title);
    pres.width = 1280;
    pres.height = 720;
    pres.slides.clear();
    if (slideTexts.isEmpty) {
      final recovered = cfb.recoverText();
      final texts = recovered.take(8).join('\n');
      final slide = Slide(id: 'sl1', layout: SlideLayout.blank);
      final shape = SlideShape(
        id: 'sp1',
        kind: ShapeKind.text,
        x: 80,
        y: 80,
        width: 1120,
        height: 540,
        text: texts.isEmpty ? '（空白演示文稿）' : texts,
        fontSize: 20,
        anchor: 1,
        paragraphs: [
          SlideTextParagraph(
            runs: [SlideTextRun(text: texts.isEmpty ? '（空白演示文稿）' : texts, fontSize: 20, color: 0xFF1F2937)],
            lineSpacing: 1.3,
          ),
        ],
      );
      slide.shapes.add(shape);
      pres.slides.add(slide);
    } else {
      for (var i = 0; i < slideTexts.length; i++) {
        final boxes = List<_TextBox>.from(slideTexts[i]);
        // Prefer a real title placeholder (textType 0); among those pick the
        // longest string, otherwise fall back to the first text box.
        bool hasCjk(String t) => RegExp(r'[\u4e00-\u9fa5]').hasMatch(t);
        var titleIndex = -1;
        // First CJK title placeholder in z-order is the headline (earlier boxes
        // are usually small all-caps kickers).
        for (var b = 0; b < boxes.length; b++) {
          if (boxes[b].textType == 0 && hasCjk(boxes[b].text)) {
            titleIndex = b;
            break;
          }
        }
        if (titleIndex < 0) {
          for (var b = 0; b < boxes.length; b++) {
            if (hasCjk(boxes[b].text)) {
              titleIndex = b;
              break;
            }
          }
        }
        if (titleIndex < 0) {
          titleIndex = 0;
          var bestLen = -1;
          for (var b = 0; b < boxes.length; b++) {
            if (boxes[b].text.trim().length > bestLen) {
              bestLen = boxes[b].text.trim().length;
              titleIndex = b;
            }
          }
        }
        final titleBox = boxes.removeAt(titleIndex);
        final slide = Slide(id: 'sl${i + 1}', layout: SlideLayout.blank);
        final titleText = titleBox.text.trim();
        slide.shapes.add(SlideShape(
          id: 'sp_t',
          kind: ShapeKind.text,
          x: 72,
          y: 44,
          width: 1136,
          height: 110,
          text: titleText,
          fontSize: 32,
          bold: true,
          color: 0xFF10233F,
          anchor: 1,
          paragraphs: [
            for (final line in _lines(titleText))
              SlideTextParagraph(
                runs: [SlideTextRun(text: line, fontSize: 32, bold: true, color: 0xFF10233F)],
                lineSpacing: 1.15,
              ),
          ],
        ));
        final bodyParagraphs = <SlideTextParagraph>[];
        var hadBody = false;
        for (final box in boxes) {
          for (final line in _lines(box.text)) {
            if (line.trim().isEmpty) {
              bodyParagraphs.add(SlideTextParagraph(
                runs: [SlideTextRun(text: '', fontSize: 20, color: 0xFF1F2937)],
                lineSpacing: 1.3,
              ));
            } else {
              hadBody = true;
              bodyParagraphs.add(SlideTextParagraph(
                runs: [SlideTextRun(text: line, fontSize: 20, color: 0xFF1F2937)],
                bullet: true,
                indent: 28,
                spaceAfter: 6,
                lineSpacing: 1.3,
              ));
            }
          }
        }
        if (hadBody) {
          slide.shapes.add(SlideShape(
            id: 'sp_b',
            kind: ShapeKind.text,
            x: 72,
            y: 190,
            width: 1136,
            height: 470,
            text: bodyParagraphs.map((p) => p.text).join('\n'),
            fontSize: 20,
            color: 0xFF1F2937,
            anchor: 1,
            paragraphs: bodyParagraphs,
          ));
        }
        pres.slides.add(slide);
      }
    }
    if (pres.slides.isEmpty) {
      pres.slides.add(Slide(id: 'sl1', layout: SlideLayout.blank));
    }
    pres.selectedIndex = 0;
    pres.clearHistory();
    return pres;
  }

  static List<String> _lines(String text) {
    return text
        .split(RegExp(r'[\r\n\u000b]'))
        .map((e) => e.replaceAll(RegExp(r'[\u0000-\u0008\u000e-\u001f]'), '').trim())
        .where((e) => true)
        .toList();
  }

  static void _collectSlideContainers(
    Uint8List data,
    int start,
    int end,
    List<List<_TextBox>> out,
    int depth,
  ) {
    if (depth > 30) return;
    final r = LegacyReader(data);
    var pos = start;
    while (pos + 8 <= end) {
      final verInst = r.u16(pos);
      final recType = r.u16(pos + 2);
      final recLen = r.u32(pos + 4);
      final body = pos + 8;
      if (recLen < 0 || body + recLen > end) break;
      final ver = verInst & 0x0F;
      if (recType == 1006 && ver == 0x0F) {
        // SlideContainer
        final boxes = <_TextBox>[];
        _parseSlideContainer(data, body, body + recLen, boxes, 0);
        out.add(boxes);
      } else if (ver == 0x0F) {
        _collectSlideContainers(data, body, body + recLen, out, depth + 1);
      }
      pos = body + recLen;
    }
  }

  static void _parseSlideContainer(
    Uint8List data,
    int start,
    int end,
    List<_TextBox> out,
    int depth,
  ) {
    if (depth > 20) return;
    final r = LegacyReader(data);
    var pos = start;
    int? pendingType;
    while (pos + 8 <= end) {
      final verInst = r.u16(pos);
      final recType = r.u16(pos + 2);
      final recLen = r.u32(pos + 4);
      final body = pos + 8;
      if (recLen < 0 || body + recLen > end) break;
      final ver = verInst & 0x0F;
      if (recType == 3999 && recLen >= 4) {
        pendingType = r.u32(body);
      } else if (recType == 4000) {
        out.add(_TextBox(r.utf16(body, recLen ~/ 2), pendingType ?? 0));
        pendingType = null;
      } else if (recType == 4002) {
        out.add(_TextBox(String.fromCharCodes(data.sublist(body, body + recLen)), pendingType ?? 0));
        pendingType = null;
      } else if (ver == 0x0F) {
        _parseSlideContainer(data, body, body + recLen, out, depth + 1);
      }
      pos = body + recLen;
    }
  }

  static void _collectSlideLists(
    Uint8List data,
    int start,
    int end,
    List<_SlideList> out,
    int depth,
  ) {
    if (depth > 40) return;
    final r = LegacyReader(data);
    var pos = start;
    while (pos + 8 <= end) {
      final verInst = r.u16(pos);
      final recType = r.u16(pos + 2);
      final recLen = r.u32(pos + 4);
      final body = pos + 8;
      if (recLen < 0 || body + recLen > end) break;
      final ver = verInst & 0x0F;
      final inst = verInst >> 4;
      if (recType == 0x0FF0 && inst == 0) {
        // SlideListWithText (slides)
        final list = _parseSlideList(data, body, body + recLen);
        out.add(list);
      } else if (ver == 0x0F || _isContainer(recType)) {
        _collectSlideLists(data, body, body + recLen, out, depth + 1);
      }
      pos = body + recLen;
    }
  }

  static bool _isContainer(int type) {
    // Document, Slide, MainMaster, Notes, Handout, OutlineView etc.
    return type == 1000 ||
        type == 1001 ||
        type == 1006 ||
        type == 1007 ||
        type == 1008 ||
        type == 1009 ||
        type == 1010 ||
        type == 4080;
  }

  static _SlideList _parseSlideList(Uint8List data, int start, int end) {
    final r = LegacyReader(data);
    final list = _SlideList();
    var pos = start;
    List<_TextBox>? current;
    int? pendingType;
    while (pos + 8 <= end) {
      final verInst = r.u16(pos);
      final recType = r.u16(pos + 2);
      final recLen = r.u32(pos + 4);
      final body = pos + 8;
      if (recLen < 0 || body + recLen > end) break;
      if (recType == 1011) {
        // SlidePersistAtom starts a new slide.
        current = <_TextBox>[];
        list.slides.add(current);
      } else if (recType == 3999 && recLen >= 4) {
        // TextHeaderAtom
        pendingType = r.u32(body);
      } else if (recType == 4000) {
        // TextCharsAtom (UTF-16LE)
        final text = r.utf16(body, recLen ~/ 2);
        if (current != null) current.add(_TextBox(text, pendingType ?? 0));
        pendingType = null;
      } else if (recType == 4002) {
        // TextBytesAtom (Latin-1)
        final text = String.fromCharCodes(data.sublist(body, body + recLen));
        if (current != null) current.add(_TextBox(text, pendingType ?? 0));
        pendingType = null;
      } else if (recType == 4001) {
        // TextRulerAtom, skip
      } else if (recLen > 0 && (verInst & 0x0F) == 0x0F) {
        // nested container (e.g. style atoms) - ignore
      }
      pos = body + recLen;
    }
    // Drop empty slides (no text boxes).
    list.slides.removeWhere((s) => s.isEmpty);
    return list;
  }
}

class _TextBox {
  _TextBox(this.text, this.textType);
  final String text;
  final int textType;
}

class _SlideList {
  final List<List<_TextBox>> slides = <List<_TextBox>>[];

  int get textCount => slides.fold<int>(0, (a, s) => a + s.length);
  List<List<_TextBox>> get items => slides;
}
