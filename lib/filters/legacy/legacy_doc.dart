import 'dart:typed_data';

import '../../core/io/cfb.dart';
import '../../model/text/text_document.dart';

/// Word 97-2003 (.doc) / WPS Writer (.wps) text importer.
///
/// Reads the OLE2 container, resolves the piece table in the table stream and
/// rebuilds paragraphs. Character/paragraph formatting is intentionally basic:
/// legacy binary CHPX/PAPX tables are not interpreted yet.
class LegacyDocParser {
  static TextDocument parse(Uint8List bytes, String title) {
    final cfb = CfbFile.tryParse(bytes);
    if (cfb == null) throw const FormatException('不是有效的 OLE 复合文档');
    final word = cfb.readStream('WordDocument');
    if (word == null) {
      throw const FormatException('不是 Word 97-2003 文档（缺少 WordDocument 流）');
    }
    final reader = LegacyReader(word);
    final flags = reader.u16(0x0A);
    final tableName = (flags & 0x0200) != 0 ? '1Table' : '0Table';
    final table = cfb.readStream(tableName) ?? cfb.readStream('1Table') ?? cfb.readStream('0Table');
    if (table == null) throw const FormatException('缺少 Word 表格流');

    final ccpText = reader.u32(0x4C);
    final fcClx = reader.u32(0x01A2);
    final lcbClx = reader.u32(0x01A6);

    var text = '';
    if (fcClx > 0 && lcbClx > 0 && fcClx + lcbClx <= table.length) {
      text = _readPieceTable(word, table, fcClx, lcbClx, ccpText);
    }
    if (text.isEmpty) {
      text = _fallbackText(word);
    }
    final cleaned = _stripFields(text);
    final doc = TextDocument(title: title);
    doc.blocks.clear();
    doc.defaultFont = '宋体';
    doc.defaultFontSize = 10.5;
    _appendParagraphs(doc, cleaned);
    if (doc.blocks.isEmpty) doc.blocks.add(ParagraphBlock(id: newBlockId()));
    doc.clearHistory();
    return doc;
  }

  static String _readPieceTable(
      Uint8List word, Uint8List table, int fcClx, int lcbClx, int ccpText) {
    final tr = LegacyReader(table);
    var p = fcClx;
    final end = fcClx + lcbClx;
    var guard = 0;
    while (p < end && guard++ < 10000) {
      final type = tr.u8(p);
      if (type == 1) {
        // Prc: 0x01 + 2-byte cbGrpprl + payload.
        final cb = tr.u16(p + 1);
        p += 3 + cb;
      } else if (type == 2) {
        final lcb = tr.u32(p + 1);
        final start = p + 5;
        if (lcb < 16 || start + lcb > table.length) return '';
        final n = (lcb - 4) ~/ 12;
        if (n <= 0) return '';
        final cps = <int>[];
        for (var i = 0; i <= n; i++) {
          cps.add(tr.u32(start + i * 4));
        }
        final pcdBase = start + (n + 1) * 4;
        final out = StringBuffer();
        for (var i = 0; i < n; i++) {
          final cpStart = cps[i];
          final cpEnd = cps[i + 1];
          if (cpStart >= ccpText) break;
          final count = ((cpEnd > ccpText ? ccpText : cpEnd) - cpStart).clamp(0, 1 << 30);
          if (count <= 0) continue;
          final fc = tr.u32(pcdBase + i * 8 + 2);
          final compressed = (fc & 0x40000000) != 0;
          final offset = compressed ? (fc & 0x3FFFFFFF) >> 1 : (fc & 0x3FFFFFFF);
          if (compressed) {
            final bytes = <int>[];
            for (var k = 0; k < count && offset + k < word.length; k++) {
              bytes.add(word[offset + k]);
            }
            out.write(String.fromCharCodes(bytes));
          } else {
            final units = <int>[];
            for (var k = 0; k < count; k++) {
              final pos = offset + k * 2;
              if (pos + 1 >= word.length) break;
              units.add(word[pos] | (word[pos + 1] << 8));
            }
            out.write(String.fromCharCodes(units));
          }
        }
        return out.toString();
      } else {
        break;
      }
    }
    return '';
  }

  static String _fallbackText(Uint8List word) {
    // Scan for UTF-16LE runs when the piece table is missing or damaged.
    final buffer = StringBuffer();
    var i = 0x800 < word.length ? 0x800 : 0;
    while (i + 1 < word.length) {
      final cu = word[i] | (word[i + 1] << 8);
      if (cu == 0x0D || (cu >= 0x20 && cu < 0xD800) || (cu > 0xDFFF && cu <= 0xFFFD)) {
        buffer.writeCharCode(cu);
        i += 2;
      } else {
        if (buffer.isNotEmpty) buffer.write('\r');
        i += 2;
      }
    }
    return buffer.toString();
  }

  /// Strips Word field instructions: \x13 instruction \x14 result \x15.
  static String _stripFields(String input) {
    final out = StringBuffer();
    var skipping = 0;
    for (final rune in input.runes) {
      if (rune == 0x13) {
        skipping++;
      } else if (rune == 0x14) {
        if (skipping > 0) skipping--;
      } else if (rune == 0x15) {
        if (skipping > 0) skipping--;
      } else if (skipping == 0) {
        if (rune == 0x0B) {
          out.write('\n');
        } else if (rune == 0x0C) {
          out.write('\u000c');
        } else if (rune == 0x0D || rune == 0x0A) {
          out.write('\r');
        } else if (rune == 0x07) {
          out.write('\t');
        } else if (rune == 0x1E) {
          out.write('-');
        } else if (rune == 0x1F) {
          // optional hyphen
        } else if (rune == 0x00 || rune == 0x08) {
          // ignore
        } else if (rune == 0x09 || rune >= 0x20) {
          out.writeCharCode(rune);
        }
      }
    }
    return out.toString();
  }

  static void _appendParagraphs(TextDocument doc, String text) {
    final paragraphs = text.replaceAll('\r\n', '\r').split('\r');
    for (final raw in paragraphs) {
      final pieces = raw.split('\u000c');
      for (var i = 0; i < pieces.length; i++) {
        if (i > 0) {
          doc.blocks.add(ParagraphBlock(id: newBlockId(), type: BlockType.pageBreak));
        }
        final line = pieces[i].replaceAll('\u0000', '').trimRight();
        if (line.trim().isEmpty) continue;
        doc.blocks.add(ParagraphBlock(
          id: newBlockId(),
          text: line,
          base: const CharFormat(fontSize: 10.5),
          lineHeight: 1.5,
          spaceAfterPt: 6,
        ));
      }
    }
  }
}
