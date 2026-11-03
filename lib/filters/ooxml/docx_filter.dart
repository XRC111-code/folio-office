import 'dart:typed_data';

import 'package:xml/xml.dart';

import '../../core/document.dart';
import '../../core/filter.dart';
import '../../core/io/ooxml_package.dart';
import '../../core/units.dart';
import '../../model/text/text_document.dart';

const _wNs = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const _rNs = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';

String esc(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String colorHex(int? argb) {
  if (argb == null) return '000000';
  final hex = (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
  return hex;
}

/// DOCX (WordprocessingML) import/export filter.
class DocxFilter extends OfficeFilter {
  @override
  OfficeFormat get format => const OfficeFormat(
        id: 'ooxml.docx',
        name: 'Word 文档',
        extension: 'docx',
        mime: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        kind: DocKind.text,
        description: 'Office Open XML 文字文档',
      );

  @override
  int match(FileProbe probe) {
    var score = super.match(probe);
    if (probe.extension == 'docx') score += 10;
    return score;
  }

  // ---------------------------------------------------------------------------
  // Import
  // ---------------------------------------------------------------------------

  @override
  Future<OfficeDocument> importDocument(FileProbe probe) async {
    final pkg = probe.package;
    if (pkg == null) throw const FormatException('文件不是有效的 OOXML 包');
    final documentXml = pkg.readXml('word/document.xml');
    if (documentXml == null) throw const FormatException('缺少 word/document.xml');

    final doc = TextDocument(title: probe.baseName);
    final styleMap = _readStyles(pkg);
    final body = _firstLocal(documentXml.rootElement, 'body');
    if (body != null) {
      for (final child in body.children.whereType<XmlElement>()) {
        switch (child.name.local) {
          case 'p':
            doc.blocks.add(_readParagraph(child, styleMap));
            break;
          case 'tbl':
            doc.blocks.add(_readTable(child));
            break;
          case 'sectPr':
            _readSection(child, doc);
            break;
          default:
            break;
        }
      }
    }
    if (doc.blocks.isEmpty) doc.blocks.add(ParagraphBlock(id: newBlockId()));
    doc.clearHistory();
    return doc;
  }

  Map<String, String> _readStyles(OoxmlPackage pkg) {
    final result = <String, String>{};
    final styles = pkg.readXml('word/styles.xml');
    if (styles == null) return result;
    for (final style in styles.rootElement.children.whereType<XmlElement>()) {
      if (style.name.local != 'style') continue;
      final id = _attrVal(style, 'styleId');
      if (id == null) continue;
      final nameEl = _childLocal(style, 'name');
      final name = nameEl == null ? id : (_attrVal(nameEl, 'val') ?? id);
      result[id] = name;
    }
    return result;
  }

  ParagraphBlock _readParagraph(XmlElement p, Map<String, String> styleMap) {
    final block = ParagraphBlock(id: newBlockId());
    final pPr = _childLocal(p, 'pPr');
    var headingLevel = 0;
    var numId = '';
    if (pPr != null) {
      final pStyle = _childLocal(pPr, 'pStyle');
      if (pStyle != null) {
        final id = _attrVal(pStyle, 'val');
        if (id != null) {
          final name = styleMap[id] ?? id;
          final match = RegExp(r'(?:heading|标题)\s*([1-3])', caseSensitive: false).firstMatch(name) ??
              RegExp(r'([1-3])').firstMatch(id);
          if (match != null && (name.toLowerCase().contains('head') || name.contains('标题') || id.toLowerCase().contains('heading'))) {
            headingLevel = int.parse(match.group(1)!);
          }
        }
      }
      final jc = _childLocal(pPr, 'jc');
      if (jc != null) {
        switch (_attrVal(jc, 'val')) {
          case 'center':
            block.align = TextAlignKind.center;
            break;
          case 'right':
          case 'end':
            block.align = TextAlignKind.right;
            break;
          case 'both':
          case 'distribute':
            block.align = TextAlignKind.justify;
            break;
          default:
            block.align = TextAlignKind.left;
        }
      }
      final spacing = _childLocal(pPr, 'spacing');
      if (spacing != null) {
        final before = double.tryParse(_attrVal(spacing, 'before') ?? '');
        final after = double.tryParse(_attrVal(spacing, 'after') ?? '');
        final line = double.tryParse(_attrVal(spacing, 'line') ?? '');
        if (before != null) block.spaceBeforePt = before / 20;
        if (after != null) block.spaceAfterPt = after / 20;
        if (line != null && line > 0) block.lineHeight = line / 240;
      }
      final ind = _childLocal(pPr, 'ind');
      if (ind != null) {
        final left = double.tryParse(_attrVal(ind, 'left') ?? _attrVal(ind, 'start') ?? '');
        final first = double.tryParse(_attrVal(ind, 'firstLine') ?? '');
        final hanging = double.tryParse(_attrVal(ind, 'hanging') ?? '');
        if (left != null) block.indentLeftPt = left / 20;
        if (first != null) block.firstLineIndentPt = first / 20;
        if (hanging != null) block.firstLineIndentPt = -hanging / 20;
      }
      final numPr = _childLocal(pPr, 'numPr');
      if (numPr != null) {
        numId = _attrVal(_childLocal(numPr, 'numId') ?? numPr, 'val') ?? '';
        final ilvl = double.tryParse(_attrVal(_childLocal(numPr, 'ilvl') ?? numPr, 'val') ?? '');
        if (ilvl != null) block.listLevel = ilvl.toInt();
      }
    }

    // Runs
    final buffer = StringBuffer();
    final runs = <StyleRun>[];
    for (final node in p.descendants.whereType<XmlElement>()) {
      if (node.name.local == 'r') {
        final rPr = _childLocal(node, 'rPr');
        final fmt = rPr == null ? CharFormat.empty : _readCharFormat(rPr);
        final start = buffer.length;
        for (final child in node.children.whereType<XmlElement>()) {
          switch (child.name.local) {
            case 't':
              buffer.write(child.innerText);
              break;
            case 'br':
            case 'cr':
              buffer.write('\n');
              break;
            case 'tab':
              buffer.write('\t');
              break;
            case 'sym':
              final code = _attrVal(child, 'char');
              if (code != null) {
                final v = int.tryParse(code, radix: 16);
                if (v != null) buffer.writeCharCode(v);
              }
              break;
            default:
              break;
          }
        }
        final end = buffer.length;
        if (end > start && fmt != CharFormat.empty) {
          runs.add(StyleRun(start, end, fmt));
        }
      }
    }

    block.text = buffer.toString().replaceAll('\u0000', '');
    block.runs.addAll(runs);
    block.normalize();

    if (headingLevel == 1) {
      block.type = BlockType.heading1;
    } else if (headingLevel == 2) {
      block.type = BlockType.heading2;
    } else if (headingLevel == 3) {
      block.type = BlockType.heading3;
    } else if (numId.isNotEmpty) {
      block.type = block.text.trimLeft().startsWith('•') ? BlockType.bullet : BlockType.numbered;
    }
    if (block.base.fontSize == null) {
      block.base = block.base.copyWith(fontSize: _defaultSizeFor(block.type));
    }
    if (block.type.isHeading) {
      block.base = block.base.copyWith(bold: true, fontSize: _defaultSizeFor(block.type));
    }
    return block;
  }

  double _defaultSizeFor(BlockType type) {
    switch (type) {
      case BlockType.heading1:
        return 22;
      case BlockType.heading2:
        return 16;
      case BlockType.heading3:
        return 14;
      default:
        return 12;
    }
  }

  CharFormat _readCharFormat(XmlElement rPr) {
    bool flag(String name) {
      final el = _childLocal(rPr, name);
      if (el == null) return false;
      final val = _attrVal(el, 'val') ?? 'true';
      return val != '0' && val.toLowerCase() != 'false' && val.toLowerCase() != 'off';
    }

    final fonts = _childLocal(rPr, 'rFonts');
    final fontName = fonts == null
        ? null
        : (_attrVal(fonts, 'eastAsia') ?? _attrVal(fonts, 'ascii') ?? _attrVal(fonts, 'hAnsi'));
    final sz = _childLocal(rPr, 'sz');
    final color = _childLocal(rPr, 'color');
    final colorVal = color == null ? null : _attrVal(color, 'val');
    int? colorInt;
    if (colorVal != null && RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(colorVal)) {
      colorInt = 0xFF000000 | int.parse(colorVal, radix: 16);
    }
    return CharFormat(
      fontFamily: fontName,
      fontSize: sz == null ? null : (double.tryParse(_attrVal(sz, 'val') ?? '') ?? 24) / 2,
      bold: flag('b'),
      italic: flag('i'),
      underline: flag('u'),
      strike: flag('strike'),
      color: colorInt,
      superscript: _attrVal(_childLocal(rPr, 'vertAlign') ?? rPr, 'val') == 'superscript',
      subscript: _attrVal(_childLocal(rPr, 'vertAlign') ?? rPr, 'val') == 'subscript',
    );
  }

  TableBlock _readTable(XmlElement tbl) {
    final rows = <List<TableCellData>>[];
    for (final tr in tbl.children.whereType<XmlElement>()) {
      if (tr.name.local != 'tr') continue;
      final cells = <TableCellData>[];
      for (final tc in tr.children.whereType<XmlElement>()) {
        if (tc.name.local != 'tc') continue;
        final buffer = StringBuffer();
        for (final p in tc.descendants.whereType<XmlElement>()) {
          if (p.name.local == 'p') {
            if (buffer.isNotEmpty) buffer.write('\n');
            for (final t in p.descendants.whereType<XmlElement>()) {
              if (t.name.local == 't') buffer.write(t.innerText);
            }
          }
        }
        cells.add(TableCellData(text: buffer.toString()));
      }
      rows.add(cells);
    }
    return TableBlock(id: newBlockId(), rows: rows, headerRow: rows.length > 1);
  }

  void _readSection(XmlElement sectPr, TextDocument doc) {
    final pgSz = _childLocal(sectPr, 'pgSz');
    final pgMar = _childLocal(sectPr, 'pgMar');
    final setup = doc.pageSetup;
    if (pgSz != null) {
      final w = double.tryParse(_attrVal(pgSz, 'w') ?? '');
      final h = double.tryParse(_attrVal(pgSz, 'h') ?? '');
      if (w != null && h != null) {
        setup.orientation = w > h ? PageOrientation.landscape : PageOrientation.portrait;
        final longSide = w > h ? w : h;
        final shortSide = w > h ? h : w;
        if ((longSide - 16838).abs() < 200 && (shortSide - 11906).abs() < 200) {
          setup.paper = PaperSize.a4;
        } else if ((longSide - 15840).abs() < 200 && (shortSide - 12240).abs() < 200) {
          setup.paper = PaperSize.letter;
        } else if ((longSide - 11906).abs() < 200 && (shortSide - 8391).abs() < 200) {
          setup.paper = PaperSize.a5;
        } else {
          setup.paper = PaperSize.a4;
        }
      }
    }
    if (pgMar != null) {
      double? read(String key) => double.tryParse(_attrVal(pgMar, key) ?? '');
      final top = read('top');
      final bottom = read('bottom');
      final left = read('left');
      final right = read('right');
      if (top != null) setup.marginTopPt = top / 20;
      if (bottom != null) setup.marginBottomPt = bottom / 20;
      if (left != null) setup.marginLeftPt = left / 20;
      if (right != null) setup.marginRightPt = right / 20;
    }
  }

  // ---------------------------------------------------------------------------
  // Export
  // ---------------------------------------------------------------------------

  @override
  Future<Uint8List> exportDocument(OfficeDocument document) async {
    final doc = document as TextDocument;
    final writer = OoxmlWriter();

    writer.addXmlPart(
      'word/document.xml',
      _documentXml(doc),
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml',
    );
    writer.addXmlPart(
      'word/styles.xml',
      _stylesXml(),
      'application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml',
    );
    writer.addXmlPart(
      'word/numbering.xml',
      _numberingXml(),
      'application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml',
    );
    writer.addXmlPart(
      'docProps/core.xml',
      _coreXml(doc.title),
      'application/vnd.openxmlformats-package.core-properties+xml',
    );
    writer.addDefaultExtension('docx', 'application/octet-stream');
    writer.addRelationships('_rels/.rels', [
      {
        'id': 'rId1',
        'type': 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument',
        'target': 'word/document.xml',
      },
      {
        'id': 'rId2',
        'type': 'http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties',
        'target': 'docProps/core.xml',
      },
    ]);
    writer.addRelationships('word/_rels/document.xml.rels', [
      {
        'id': 'rId1',
        'type': 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles',
        'target': 'styles.xml',
      },
      {
        'id': 'rId2',
        'type': 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/numbering',
        'target': 'numbering.xml',
      },
    ]);
    return writer.encode();
  }

  String _documentXml(TextDocument doc) {
    final buffer = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<w:document xmlns:w="$_wNs" xmlns:r="$_rNs"><w:body>');

    for (final block in doc.blocks) {
      if (block is ParagraphBlock) {
        buffer.write(_paragraphXml(block, doc));
      } else if (block is TableBlock) {
        buffer.write(_tableXml(block));
      }
    }

    final setup = doc.pageSetup;
    final w = Units.ptToPx(0) + setup.widthPt; // widthPt is already in points
    final h = setup.heightPt;
    buffer
      ..write('<w:sectPr>')
      ..write('<w:pgSz w:w="${(w * 20).round()}" w:h="${(h * 20).round()}"/>')
      ..write('<w:pgMar w:top="${(setup.marginTopPt * 20).round()}" '
          'w:right="${(setup.marginRightPt * 20).round()}" '
          'w:bottom="${(setup.marginBottomPt * 20).round()}" '
          'w:left="${(setup.marginLeftPt * 20).round()}" '
          'w:header="851" w:footer="992" w:gutter="0"/>')
      ..write('<w:cols w:space="425"/>')
      ..write('<w:docGrid w:type="lines" w:linePitch="312"/>')
      ..write('</w:sectPr>')
      ..write('</w:body></w:document>');
    return buffer.toString();
  }

  String _paragraphXml(ParagraphBlock block, TextDocument doc) {
    final buffer = StringBuffer('<w:p>');
    final pPr = StringBuffer();
    if (block.type.isHeading) {
      pPr.write('<w:pStyle w:val="Heading${block.type.headingLevel}"/>');
    }
    if (block.align != TextAlignKind.left) {
      final jc = block.align == TextAlignKind.center
          ? 'center'
          : block.align == TextAlignKind.right
              ? 'right'
              : 'both';
      pPr.write('<w:jc w:val="$jc"/>');
    }
    if (block.isList) {
      pPr.write('<w:numPr><w:ilvl w:val="${block.listLevel}"/>'
          '<w:numId w:val="${block.type == BlockType.bullet ? 2 : 1}"/></w:numPr>');
    }
    pPr.write('<w:spacing w:before="${(block.spaceBeforePt * 20).round()}" '
        'w:after="${(block.spaceAfterPt * 20).round()}" '
        'w:line="${(block.lineHeight * 240).round()}" w:lineRule="auto"/>');
    final indentBits = <String>[];
    if (block.indentLeftPt != 0) indentBits.add('w:left="${(block.indentLeftPt * 20).round()}"');
    if (block.firstLineIndentPt > 0) {
      indentBits.add('w:firstLine="${(block.firstLineIndentPt * 20).round()}"');
    } else if (block.firstLineIndentPt < 0) {
      indentBits.add('w:hanging="${(-block.firstLineIndentPt * 20).round()}"');
    }
    if (indentBits.isNotEmpty) pPr.write('<w:ind ${indentBits.join(' ')}/>');
    if (block.type == BlockType.quote) {
      pPr.write('<w:pBdr><w:left w:val="single" w:sz="18" w:space="8" w:color="C9D3E0"/></w:pBdr>'
          '<w:shd w:val="clear" w:color="auto" w:fill="F5F7FA"/>');
    }
    if (pPr.isNotEmpty) buffer.write('<w:pPr>$pPr</w:pPr>');

    final runs = densifyRuns(block);
    if (runs.isEmpty && block.text.isEmpty) {
      buffer.write('<w:r><w:rPr>${_rPrXml(block.base, doc)}</w:rPr><w:t xml:space="preserve"></w:t></w:r>');
    }
    for (final run in runs) {
      final text = block.text.substring(run.start, run.end);
      if (text.isEmpty) continue;
      final fmt = run.format.fontSize == null ? run.format.copyWith(fontSize: doc.defaultFontSize) : run.format;
      buffer.write('<w:r><w:rPr>${_rPrXml(fmt, doc)}</w:rPr>');
      final segments = text.split('\n');
      for (var i = 0; i < segments.length; i++) {
        if (i > 0) buffer.write('<w:br/>');
        if (segments[i].isNotEmpty) {
          buffer.write('<w:t xml:space="preserve">${esc(segments[i])}</w:t>');
        }
      }
      buffer.write('</w:r>');
    }
    buffer.write('</w:p>');
    return buffer.toString();
  }

  String _rPrXml(CharFormat fmt, TextDocument doc) {
    final buffer = StringBuffer();
    final font = fmt.fontFamily ?? doc.defaultFont;
    buffer.write('<w:rFonts w:ascii="${esc(font)}" w:eastAsia="${esc(font)}" w:hAnsi="${esc(font)}"/>');
    if (fmt.bold) buffer.write('<w:b/>');
    if (fmt.italic) buffer.write('<w:i/>');
    if (fmt.underline) buffer.write('<w:u w:val="single"/>');
    if (fmt.strike) buffer.write('<w:strike/>');
    if (fmt.color != null) buffer.write('<w:color w:val="${colorHex(fmt.color)}"/>');
    if (fmt.highlight != null) buffer.write('<w:highlight w:val="yellow"/>');
    final size = fmt.fontSize ?? doc.defaultFontSize;
    buffer.write('<w:sz w:val="${(size * 2).round()}"/>');
    buffer.write('<w:szCs w:val="${(size * 2).round()}"/>');
    return buffer.toString();
  }

  String _tableXml(TableBlock table) {
    if (table.rows.isEmpty) return '';
    final buffer = StringBuffer('<w:tbl><w:tblPr>'
        '<w:tblStyle w:val="TableGrid"/>'
        '<w:tblW w:w="0" w:type="auto"/>'
        '<w:tblBorders>'
        '<w:top w:val="single" w:sz="4" w:space="0" w:color="BFC8D6"/>'
        '<w:left w:val="single" w:sz="4" w:space="0" w:color="BFC8D6"/>'
        '<w:bottom w:val="single" w:sz="4" w:space="0" w:color="BFC8D6"/>'
        '<w:right w:val="single" w:sz="4" w:space="0" w:color="BFC8D6"/>'
        '<w:insideH w:val="single" w:sz="4" w:space="0" w:color="BFC8D6"/>'
        '<w:insideV w:val="single" w:sz="4" w:space="0" w:color="BFC8D6"/>'
        '</w:tblBorders></w:tblPr><w:tblGrid>');
    final columnCount = table.rows.map((r) => r.length).fold<int>(0, (a, b) => a > b ? a : b);
    final widths = table.columnWidthsPt ?? List<double>.filled(columnCount, 4680 / columnCount);
    for (var c = 0; c < columnCount; c++) {
      buffer.write('<w:gridCol w:w="${(widths[c] * 20).round()}"/>');
    }
    buffer.write('</w:tblGrid>');
    for (var r = 0; r < table.rows.length; r++) {
      buffer.write('<w:tr>');
      final row = table.rows[r];
      for (var c = 0; c < columnCount; c++) {
        final cell = c < row.length ? row[c] : TableCellData();
        buffer.write('<w:tc><w:tcPr><w:tcW w:w="${(widths[c] * 20).round()}" w:type="dxa"/>'
            '${r == 0 && table.headerRow ? '<w:shd w:val="clear" w:color="auto" w:fill="EDF2FB"/>' : ''}'
            '</w:tcPr><w:p><w:pPr><w:spacing w:after="0"/></w:pPr>');
        for (final line in cell.text.split('\n')) {
          buffer.write('<w:r>${r == 0 && table.headerRow ? '<w:rPr><w:b/></w:rPr>' : ''}'
              '<w:t xml:space="preserve">${esc(line)}</w:t></w:r><w:br/>');
        }
        buffer.write('</w:p></w:tc>');
      }
      buffer.write('</w:tr>');
    }
    buffer.write('</w:tbl>');
    return buffer.toString();
  }

  String _stylesXml() {
    String headingStyle(int level, int size, String name) => '''
<w:style w:type="paragraph" w:styleId="Heading$level">
  <w:name w:val="$name"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/>
  <w:qFormat/>
  <w:pPr><w:keepNext/><w:spacing w:before="320" w:after="160" w:line="300" w:lineRule="auto"/><w:outlineLvl w:val="${level - 1}"/></w:pPr>
  <w:rPr><w:rFonts w:ascii="微软雅黑" w:eastAsia="微软雅黑" w:hAnsi="微软雅黑"/><w:b/><w:sz w:val="${size * 2}"/></w:rPr>
</w:style>''';

    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:styles xmlns:w="$_wNs">'
        '<w:docDefaults><w:rPrDefault><w:rPr>'
        '<w:rFonts w:ascii="宋体" w:eastAsia="宋体" w:hAnsi="宋体" w:cs="Times New Roman"/>'
        '<w:sz w:val="24"/><w:szCs w:val="24"/><w:lang w:val="en-US" w:eastAsia="zh-CN"/>'
        '</w:rPr></w:rPrDefault>'
        '<w:pPrDefault><w:pPr><w:spacing w:after="120" w:line="300" w:lineRule="auto"/></w:pPr></w:pPrDefault>'
        '</w:docDefaults>'
        '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>'
        '${headingStyle(1, 22, 'heading 1')}'
        '${headingStyle(2, 16, 'heading 2')}'
        '${headingStyle(3, 14, 'heading 3')}'
        '<w:style w:type="table" w:styleId="TableGrid"><w:name w:val="Table Grid"/>'
        '<w:tblPr><w:tblBorders>'
        '<w:top w:val="single" w:sz="4" w:space="0" w:color="BFC8D6"/>'
        '<w:left w:val="single" w:sz="4" w:space="0" w:color="BFC8D6"/>'
        '<w:bottom w:val="single" w:sz="4" w:space="0" w:color="BFC8D6"/>'
        '<w:right w:val="single" w:sz="4" w:space="0" w:color="BFC8D6"/>'
        '<w:insideH w:val="single" w:sz="4" w:space="0" w:color="BFC8D6"/>'
        '<w:insideV w:val="single" w:sz="4" w:space="0" w:color="BFC8D6"/>'
        '</w:tblBorders></w:tblPr></w:style>'
        '</w:styles>';
  }

  String _numberingXml() {
    String level(int ilvl, String fmt, String text) =>
        '<w:lvl w:ilvl="$ilvl"><w:start w:val="1"/><w:numFmt w:val="$fmt"/>'
        '<w:lvlText w:val="$text"/><w:lvlJc w:val="left"/>'
        '<w:pPr><w:ind w:left="${720 + ilvl * 360}" w:hanging="360"/></w:pPr></w:lvl>';

    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:numbering xmlns:w="$_wNs">'
        '<w:abstractNum w:abstractNumId="0"><w:multiLevelType w:val="multilevel"/>'
        '${level(0, 'decimal', '%1.')}${level(1, 'decimal', '%2.')}${level(2, 'decimal', '%3.')}'
        '</w:abstractNum>'
        '<w:abstractNum w:abstractNumId="1"><w:multiLevelType w:val="multilevel"/>'
        '${level(0, 'bullet', '•')}${level(1, 'bullet', '◦')}${level(2, 'bullet', '▪')}'
        '</w:abstractNum>'
        '<w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num>'
        '<w:num w:numId="2"><w:abstractNumId w:val="1"/></w:num>'
        '</w:numbering>';
  }

  String _coreXml(String title) => '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
      'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" '
      'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">'
      '<dc:title>${esc(title)}</dc:title><dc:creator>Folio Office</dc:creator>'
      '<cp:lastModifiedBy>Folio Office</cp:lastModifiedBy>'
      '<dcterms:created xsi:type="dcterms:W3CDTF">${DateTime.now().toUtc().toIso8601String()}</dcterms:created>'
      '</cp:coreProperties>';

  // ---------------------------------------------------------------------------
  // XML helpers
  // ---------------------------------------------------------------------------

  static XmlElement? _childLocal(XmlElement parent, String local) {
    for (final child in parent.children.whereType<XmlElement>()) {
      if (child.name.local == local) return child;
    }
    return null;
  }

  static XmlElement? _firstLocal(XmlElement root, String local) {
    for (final el in root.descendants.whereType<XmlElement>()) {
      if (el.name.local == local) return el;
    }
    return null;
  }

  static String? _attrVal(XmlElement element, String local) {
    for (final attr in element.attributes) {
      if (attr.name.local == local) return attr.value;
    }
    return null;
  }
}
