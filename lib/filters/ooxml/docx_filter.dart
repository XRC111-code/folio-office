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
    final styles = _readStyles(pkg);
    final rels = _readRels(pkg, 'word/_rels/document.xml.rels');
    final body = _firstLocal(documentXml.rootElement, 'body');
    if (body != null) {
      for (final child in body.children.whereType<XmlElement>()) {
        switch (child.name.local) {
          case 'p':
            final image = _readImage(child, pkg, rels);
            if (image != null) doc.blocks.add(image);
            final boxes = _readTextBoxes(child, styles);
            if (boxes.isNotEmpty) doc.blocks.addAll(boxes);
            final paragraph = _readParagraph(child, styles);
            final onlyDrawing = (image != null || boxes.isNotEmpty) && paragraph.text.trim().isEmpty;
            if (!onlyDrawing) {
              doc.blocks.add(paragraph);
            }
            break;
          case 'tbl':
            doc.blocks.add(_readTable(child));
            break;
          case 'sectPr':
            _readSection(child, doc, pkg, rels);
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

  void _readBottomBorder(XmlElement pPr, _StyleDef def) {
    final pBdr = _childLocal(pPr, 'pBdr');
    if (pBdr == null) return;
    final bottom = _childLocal(pBdr, 'bottom');
    if (bottom == null) return;
    final val = _attrVal(bottom, 'val') ?? 'single';
    if (val == 'nil' || val == 'none') return;
    final sz = double.tryParse(_attrVal(bottom, 'sz') ?? '');
    final space = double.tryParse(_attrVal(bottom, 'space') ?? '');
    final color = _attrVal(bottom, 'color');
    def.bottomBorderWidthPt = sz == null ? 0.75 : sz / 8;
    def.bottomBorderSpacePt = space ?? 1;
    if (color != null && RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(color)) {
      def.bottomBorderColor = 0xFF000000 | int.parse(color, radix: 16);
    } else {
      def.bottomBorderColor = 0xFF000000;
    }
  }

  _DocxStyles _readStyles(OoxmlPackage pkg) {
    final result = _DocxStyles();
    final styles = pkg.readXml('word/styles.xml');
    // Theme fonts (major/minor latin + east asian).
    final theme = pkg.readXml('word/theme/theme1.xml');
    if (theme != null) {
      for (final tag in ['majorFont', 'minorFont']) {
        final el = _firstLocal(theme.rootElement, tag);
        if (el == null) continue;
        final latin = _childLocal(el, 'latin');
        final ea = _childLocal(el, 'ea');
        final l = latin == null ? null : _attrVal(latin, 'typeface');
        final e = ea == null ? null : _attrVal(ea, 'typeface');
        if (tag == 'majorFont') {
          result.majorLatin = l;
          result.majorEa = e;
        } else {
          result.minorLatin = l;
          result.minorEa = e;
        }
      }
    }
    if (styles != null) {
      final defaults = _childLocal(styles.rootElement, 'docDefaults');
      if (defaults != null) {
        final rPrDefault = _childLocal(defaults, 'rPrDefault');
        final rPr = rPrDefault == null ? null : _childLocal(rPrDefault, 'rPr');
        if (rPr != null) result.defaultRun = _readCharFormat(rPr, result);
        final pPrDefault = _childLocal(defaults, 'pPrDefault');
        final pPr = pPrDefault == null ? null : _childLocal(pPrDefault, 'pPr');
        if (pPr != null) {
          final spacing = _childLocal(pPr, 'spacing');
          if (spacing != null) {
            final before = double.tryParse(_attrVal(spacing, 'before') ?? '');
            final after = double.tryParse(_attrVal(spacing, 'after') ?? '');
            final line = double.tryParse(_attrVal(spacing, 'line') ?? '');
            if (before != null) result.defaultSpaceBefore = before / 20;
            if (after != null) result.defaultSpaceAfter = after / 20;
            if (line != null && line > 0) result.defaultLineHeight = line / 240;
          }
        }
      }
      for (final style in styles.rootElement.children.whereType<XmlElement>()) {
        if (style.name.local != 'style') continue;
        final id = _attrVal(style, 'styleId');
        if (id == null) continue;
        final nameEl = _childLocal(style, 'name');
        final name = nameEl == null ? id : (_attrVal(nameEl, 'val') ?? id);
        result.names[id] = name;
        final def = _StyleDef();
        final basedOn = _childLocal(style, 'basedOn');
        if (basedOn != null) def.basedOn = _attrVal(basedOn, 'val');
        final pPr = _childLocal(style, 'pPr');
        if (pPr != null) {
          final numPr = _childLocal(pPr, 'numPr');
          if (numPr != null) {
            final numId = _attrVal(_childLocal(numPr, 'numId') ?? numPr, 'val');
            if (numId != null) def.numId = numId;
            final ilvl = double.tryParse(_attrVal(_childLocal(numPr, 'ilvl') ?? numPr, 'val') ?? '');
            if (ilvl != null) def.listLevel = ilvl.toInt();
          }
          final spacing = _childLocal(pPr, 'spacing');
          if (spacing != null) {
            final before = double.tryParse(_attrVal(spacing, 'before') ?? '');
            final after = double.tryParse(_attrVal(spacing, 'after') ?? '');
            final line = double.tryParse(_attrVal(spacing, 'line') ?? '');
            if (before != null) def.spaceBeforePt = before / 20;
            if (after != null) def.spaceAfterPt = after / 20;
            if (line != null && line > 0) def.lineHeight = line / 240;
          }
          final ind = _childLocal(pPr, 'ind');
          if (ind != null) {
            final left = double.tryParse(_attrVal(ind, 'left') ?? _attrVal(ind, 'start') ?? '');
            final first = double.tryParse(_attrVal(ind, 'firstLine') ?? '');
            final hanging = double.tryParse(_attrVal(ind, 'hanging') ?? '');
            if (left != null) def.indentLeftPt = left / 20;
            if (first != null) def.firstLineIndentPt = first / 20;
            if (hanging != null) def.firstLineIndentPt = -hanging / 20;
          }
          final jc = _childLocal(pPr, 'jc');
          if (jc != null) {
            switch (_attrVal(jc, 'val')) {
              case 'center':
                def.align = TextAlignKind.center;
                break;
              case 'right':
              case 'end':
                def.align = TextAlignKind.right;
                break;
              case 'both':
              case 'distribute':
                def.align = TextAlignKind.justify;
                break;
              default:
                def.align = TextAlignKind.left;
            }
          }
          if (_childLocal(pPr, 'pageBreakBefore') != null) {
            final v = _attrVal(_childLocal(pPr, 'pageBreakBefore')!, 'val') ?? 'true';
            def.pageBreakBefore = !(v == '0' || v.toLowerCase() == 'false');
          }
          _readBottomBorder(pPr, def);
        }
        final rPr = _childLocal(style, 'rPr');
        if (rPr != null) def.run = _readCharFormat(rPr, result);
        result.defs[id] = def;
      }
    }
    // numbering.xml: numId -> abstractNumId -> per-level numFmt.
    final numbering = pkg.readXml('word/numbering.xml');
    if (numbering != null) {
      final abstract = <String, Map<int, String>>{};
      for (final el in numbering.rootElement.children.whereType<XmlElement>()) {
        if (el.name.local != 'abstractNum') continue;
        final aid = _attrVal(el, 'abstractNumId');
        if (aid == null) continue;
        final levels = <int, String>{};
        for (final lvl in el.children.whereType<XmlElement>()) {
          if (lvl.name.local != 'lvl') continue;
          final ilvl = int.tryParse(_attrVal(lvl, 'ilvl') ?? '0') ?? 0;
          final fmtEl = _childLocal(lvl, 'numFmt');
          levels[ilvl] = fmtEl == null ? 'decimal' : (_attrVal(fmtEl, 'val') ?? 'decimal');
        }
        abstract[aid] = levels;
      }
      for (final el in numbering.rootElement.children.whereType<XmlElement>()) {
        if (el.name.local != 'num') continue;
        final numId = _attrVal(el, 'numId');
        final aidEl = _childLocal(el, 'abstractNumId');
        final aid = aidEl == null ? null : _attrVal(aidEl, 'val');
        if (numId != null && aid != null && abstract.containsKey(aid)) {
          result.numFormats[numId] = abstract[aid]!;
        }
      }
    }
    return result;
  }

  Map<String, String> _readRels(OoxmlPackage pkg, String path) {
    final result = <String, String>{};
    final doc = pkg.readXml(path);
    if (doc == null) return result;
    for (final rel in doc.rootElement.children.whereType<XmlElement>()) {
      if (rel.name.local != 'Relationship') continue;
      final id = rel.getAttribute('Id');
      final target = rel.getAttribute('Target');
      if (id != null && target != null) result[id] = target;
    }
    return result;
  }

  ImageBlock? _readImage(XmlElement p, OoxmlPackage pkg, Map<String, String> rels) {
    for (final drawing in p.descendants.whereType<XmlElement>()) {
      if (drawing.name.local != 'drawing') continue;
      String? embed;
      double cx = 0, cy = 0;
      for (final el in drawing.descendants.whereType<XmlElement>()) {
        if (el.name.local == 'blip') embed ??= _attrAny(el, 'embed');
        if (el.name.local == 'extent') {
          cx = double.tryParse(_attrAny(el, 'cx') ?? '0') ?? 0;
          cy = double.tryParse(_attrAny(el, 'cy') ?? '0') ?? 0;
        }
      }
      if (embed == null) continue;
      final target = rels[embed];
      if (target == null) continue;
      final part = target.startsWith('/')
          ? target.substring(1)
          : (target.startsWith('media/') ? 'word/$target' : 'word/$target');
      final bytes = pkg.readBytes(part);
      if (bytes == null || bytes.isEmpty) continue;
      return ImageBlock(
        id: newBlockId(),
        bytes: bytes,
        width: Units.emuToPx(cx > 0 ? cx : 914400),
        height: Units.emuToPx(cy > 0 ? cy : 914400),
        name: target.split('/').last,
      );
    }
    return null;
  }

  static String? _attrAny(XmlElement el, String local) {
    for (final a in el.attributes) {
      if (a.name.local == local) return a.value;
    }
    return null;
  }

  ParagraphBlock _readParagraph(XmlElement p, _DocxStyles styles, {bool allowTextBoxContent = false}) {
    final block = ParagraphBlock(id: newBlockId());
    final pPr = _childLocal(p, 'pPr');
    var headingLevel = 0;
    var numId = '';
    String styleName = '';
    String? styleId;
    if (pPr != null) {
      final pStyle = _childLocal(pPr, 'pStyle');
      if (pStyle != null) styleId = _attrVal(pStyle, 'val');
    }
    final resolved = styles.resolve(styleId);
    if (styleId != null) {
      styleName = styles.names[styleId] ?? styleId;
      numId = resolved.numId ?? '';
      final lower = styleName.toLowerCase();
      final match = RegExp(r'(?:heading|标题)\s*([1-3])', caseSensitive: false).firstMatch(styleName) ??
          RegExp(r'([1-3])').firstMatch(styleId);
      if (match != null && (lower.contains('head') || styleName.contains('标题') || styleId.toLowerCase().contains('heading'))) {
        headingLevel = int.parse(match.group(1)!);
      } else if (lower == 'title' || styleName == '标题') {
        headingLevel = 1;
      }
    }

    // Style-level paragraph formatting first; direct formatting overrides.
    block.base = styles.inheritChar(styles.defaultRun, resolved.run);
    block.spaceBeforePt = resolved.spaceBeforePt ?? styles.defaultSpaceBefore ?? 0;
    block.spaceAfterPt = resolved.spaceAfterPt ?? styles.defaultSpaceAfter ?? 6;
    block.lineHeight = resolved.lineHeight ?? styles.defaultLineHeight ?? 1.5;
    block.align = resolved.align ?? TextAlignKind.left;
    block.indentLeftPt = resolved.indentLeftPt ?? 0;
    block.firstLineIndentPt = resolved.firstLineIndentPt ?? 0;
    block.listLevel = resolved.listLevel ?? 0;
    block.pageBreakBefore = resolved.pageBreakBefore ?? false;
    block.bottomBorderColor = resolved.bottomBorderColor;
    block.bottomBorderWidthPt = resolved.bottomBorderWidthPt ?? 0;
    block.bottomBorderSpacePt = resolved.bottomBorderSpacePt ?? 0;

    if (pPr != null) {
      final pbb = _childLocal(pPr, 'pageBreakBefore');
      if (pbb != null) {
        final v = _attrVal(pbb, 'val') ?? 'true';
        block.pageBreakBefore = !(v == '0' || v.toLowerCase() == 'false');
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
      final directBorder = _StyleDef();
      _readBottomBorder(pPr, directBorder);
      if (directBorder.bottomBorderColor != null) {
        block.bottomBorderColor = directBorder.bottomBorderColor;
        block.bottomBorderWidthPt = directBorder.bottomBorderWidthPt ?? block.bottomBorderWidthPt;
        block.bottomBorderSpacePt = directBorder.bottomBorderSpacePt ?? block.bottomBorderSpacePt;
      }
      final numPr = _childLocal(pPr, 'numPr');
      if (numPr != null) {
        final directNumId = _attrVal(_childLocal(numPr, 'numId') ?? numPr, 'val');
        if (directNumId != null && directNumId.isNotEmpty) numId = directNumId;
        final ilvl = double.tryParse(_attrVal(_childLocal(numPr, 'ilvl') ?? numPr, 'val') ?? '');
        if (ilvl != null) block.listLevel = ilvl.toInt();
      }
    }

    // Runs
    var sawPageBreak = false;
    final buffer = StringBuffer();
    final runs = <StyleRun>[];
    for (final node in p.descendants.whereType<XmlElement>()) {
      if (node.name.local == 'r') {
        // Runs inside text boxes are extracted as their own blocks.
        if (!allowTextBoxContent) {
          var insideBox = false;
          XmlNode? cur = node.parent;
          while (cur != null) {
            if (cur is XmlElement && cur.name.local == 'txbxContent') {
              insideBox = true;
              break;
            }
            cur = cur.parent;
          }
          if (insideBox) continue;
        }
        final rPr = _childLocal(node, 'rPr');
        final fmt = rPr == null ? CharFormat.empty : _readCharFormat(rPr, styles);
        final start = buffer.length;
        for (final child in node.children.whereType<XmlElement>()) {
          switch (child.name.local) {
            case 't':
              buffer.write(child.innerText);
              break;
            case 'br':
              final type = _attrVal(child, 'type');
              if (type == 'page') {
                sawPageBreak = true;
              } else {
                buffer.write('\n');
              }
              break;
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

    if (sawPageBreak && block.text.trim().isEmpty) {
      block.type = BlockType.pageBreak;
      return block;
    }
    final lowerName = styleName.toLowerCase();
    final styleIsBullet = lowerName.contains('list bullet') ||
        lowerName.contains('listbullet') ||
        styleName.contains('项目符号') ||
        styleName.contains('项目列表');
    final styleIsNumber = lowerName.contains('list number') ||
        lowerName.contains('listnumber') ||
        styleName.contains('编号') ||
        styleName.contains('编号列表');
    if (headingLevel == 1) {
      block.type = BlockType.heading1;
    } else if (headingLevel == 2) {
      block.type = BlockType.heading2;
    } else if (headingLevel == 3) {
      block.type = BlockType.heading3;
    } else if (numId.isNotEmpty || styleIsBullet || styleIsNumber) {
      final fmt = styles.numFormats[numId]?[block.listLevel];
      final isBullet = fmt == 'bullet' || styleIsBullet || block.text.trimLeft().startsWith('•');
      block.type = isBullet ? BlockType.bullet : BlockType.numbered;
    }
    if (block.base.fontSize == null) {
      block.base = block.base.copyWith(fontSize: _defaultSizeFor(block.type));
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

  CharFormat _readCharFormat(XmlElement rPr, _DocxStyles styles) {
    bool flag(String name) {
      final el = _childLocal(rPr, name);
      if (el == null) return false;
      final val = _attrVal(el, 'val') ?? 'true';
      return val != '0' && val.toLowerCase() != 'false' && val.toLowerCase() != 'off';
    }

    String? themeFont(String? key) {
      switch (key) {
        case 'majorHAnsi':
        case 'majorAscii':
          return styles.majorLatin;
        case 'majorEastAsia':
          return (styles.majorEa == null || styles.majorEa!.isEmpty)
              ? styles.majorLatin
              : styles.majorEa;
        case 'minorHAnsi':
        case 'minorAscii':
          return styles.minorLatin;
        case 'minorEastAsia':
          return (styles.minorEa == null || styles.minorEa!.isEmpty)
              ? styles.minorLatin
              : styles.minorEa;
      }
      return null;
    }

    final fonts = _childLocal(rPr, 'rFonts');
    String? fontName;
    if (fonts != null) {
      fontName = _attrVal(fonts, 'eastAsia') ?? _attrVal(fonts, 'ascii') ?? _attrVal(fonts, 'hAnsi');
      fontName ??= themeFont(_attrVal(fonts, 'eastAsiaTheme'));
      fontName ??= themeFont(_attrVal(fonts, 'asciiTheme'));
      fontName ??= themeFont(_attrVal(fonts, 'hAnsiTheme'));
    }
    final sz = _childLocal(rPr, 'sz');
    final color = _childLocal(rPr, 'color');
    final colorVal = color == null ? null : _attrVal(color, 'val');
    int? colorInt;
    if (colorVal != null && RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(colorVal)) {
      colorInt = 0xFF000000 | int.parse(colorVal, radix: 16);
    }
    var fmt = CharFormat(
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
    final rStyle = _childLocal(rPr, 'rStyle');
    if (rStyle != null) {
      final sid = _attrVal(rStyle, 'val');
      if (sid != null) {
        if (styles.defs.containsKey(sid)) {
          final styleRun = styles.resolve(sid).run;
          fmt = styles.inheritChar(styleRun, fmt);
        } else if (sid.toLowerCase() == 'hyperlink') {
          // Built-in latent style that many generators omit from styles.xml.
          fmt = fmt.copyWith(color: fmt.color ?? 0xFF0563C1, underline: true);
        }
      }
    }
    return fmt;
  }

  List<DocBlock> _readTextBoxes(XmlElement p, _DocxStyles styles) {
    final blocks = <DocBlock>[];
    for (final content in p.descendants.whereType<XmlElement>()) {
      if (content.name.local != 'txbxContent') continue;
      for (final child in content.children.whereType<XmlElement>()) {
        if (child.name.local == 'p') {
          final block = _readParagraph(child, styles, allowTextBoxContent: true);
          if (block.type == BlockType.pageBreak || block.text.trim().isNotEmpty || block.runs.isNotEmpty) {
            blocks.add(block);
          }
        } else if (child.name.local == 'tbl') {
          blocks.add(_readTable(child));
        }
      }
    }
    return blocks;
  }

  TableBlock _readTable(XmlElement tbl) {
    final rows = <List<TableCellData>>[];
    final colWidths = <double>[];
    final grid = _childLocal(tbl, 'tblGrid');
    if (grid != null) {
      for (final col in grid.children.whereType<XmlElement>()) {
        if (col.name.local != 'gridCol') continue;
        final w = double.tryParse(_attrVal(col, 'w') ?? '');
        if (w != null) colWidths.add(w / 20);
      }
    }
    var prevGrid = <int, TableCellData>{};
    var headerRowCount = 0;
    var trIndex = 0;
    for (final tr in tbl.children.whereType<XmlElement>()) {
      if (tr.name.local != 'tr') continue;
      final trPr = _childLocal(tr, 'trPr');
      final isHeaderRow = trPr != null && _childLocal(trPr, 'tblHeader') != null;
      if (isHeaderRow && trIndex == headerRowCount) headerRowCount++;
      trIndex++;
      final cells = <TableCellData>[];
      final curGrid = <int, TableCellData>{};
      var gridCol = 0;
      for (final tc in tr.children.whereType<XmlElement>()) {
        if (tc.name.local != 'tc') continue;
        final tcPr = _childLocal(tc, 'tcPr');
        int span = 1;
        String? vMerge;
        if (tcPr != null) {
          final gs = _childLocal(tcPr, 'gridSpan');
          if (gs != null) span = int.tryParse(_attrVal(gs, 'val') ?? '') ?? 1;
          final vm = _childLocal(tcPr, 'vMerge');
          if (vm != null) vMerge = _attrVal(vm, 'val') ?? 'continue';
        }
        if (span < 1) span = 1;

        if (vMerge != null && vMerge != 'restart') {
          final above = prevGrid[gridCol];
          if (above != null) {
            above.rowSpan += 1;
            cells.add(TableCellData(covered: true, colSpan: span));
            for (var k = 0; k < span; k++) {
              curGrid[gridCol + k] = above;
            }
          } else {
            cells.add(TableCellData(covered: true, colSpan: span));
          }
          gridCol += span;
          continue;
        }

        final cell = TableCellData(colSpan: span);
        if (tcPr != null) {
          final shd = _childLocal(tcPr, 'shd');
          final fill = shd == null ? null : _attrVal(shd, 'fill');
          if (fill != null && RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(fill)) {
            cell.fill = 0xFF000000 | int.parse(fill, radix: 16);
          }
        }
        final buffer = StringBuffer();
        var firstPara = true;
        for (final p in tc.descendants.whereType<XmlElement>()) {
          if (p.name.local != 'p') continue;
          if (!firstPara) buffer.write('\n');
          final pPr = _childLocal(p, 'pPr');
          if (pPr != null && firstPara) {
            final jc = _childLocal(pPr, 'jc');
            final v = jc == null ? null : _attrVal(jc, 'val');
            if (v == 'center') cell.align = 1;
            if (v == 'right' || v == 'end') cell.align = 2;
          }
          for (final t in p.descendants.whereType<XmlElement>()) {
            if (t.name.local != 'r') continue;
            final rPr = _childLocal(t, 'rPr');
            if (rPr != null && firstPara && buffer.isEmpty) {
              final b = _childLocal(rPr, 'b');
              if (b != null) {
                final v = _attrVal(b, 'val') ?? 'true';
                cell.bold = v != '0' && v.toLowerCase() != 'false';
              }
              final c = _childLocal(rPr, 'color');
              final cv = c == null ? null : _attrVal(c, 'val');
              if (cv != null && RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(cv)) {
                cell.color = 0xFF000000 | int.parse(cv, radix: 16);
              }
            }
            for (final tEl in t.children.whereType<XmlElement>()) {
              if (tEl.name.local == 't') buffer.write(tEl.innerText);
            }
          }
          firstPara = false;
        }
        cell.text = buffer.toString();
        cells.add(cell);
        for (var k = 0; k < span; k++) {
          curGrid[gridCol + k] = cell;
        }
        gridCol += span;
      }
      rows.add(cells);
      prevGrid = curGrid;
    }
    return TableBlock(
      id: newBlockId(),
      rows: rows,
      columnWidthsPt: colWidths.isEmpty ? null : colWidths,
      headerRow: rows.length > 1,
      headerRowCount: headerRowCount,
    );
  }

  void _readSection(XmlElement sectPr, TextDocument doc, OoxmlPackage pkg, Map<String, String> rels) {
    // Header / footer references.
    String? extractText(String partPath, {required bool isFooter}) {
      final xml = pkg.readXml(partPath);
      if (xml == null) return null;
      final parts = <String>[];
      var hasPageField = false;
      var align = 0;
      for (final p in xml.rootElement.descendants.whereType<XmlElement>()) {
        if (p.name.local != 'p') continue;
        final buffer = StringBuffer();
        for (final el in p.descendants.whereType<XmlElement>()) {
          if (el.name.local == 't') buffer.write(el.innerText);
          if (el.name.local == 'instrText' && el.innerText.toUpperCase().contains('PAGE')) {
            hasPageField = true;
          }
        }
        final pPr = _childLocal(p, 'pPr');
        final jc = pPr == null ? null : _childLocal(pPr, 'jc');
        final jv = jc == null ? null : _attrVal(jc, 'val');
        if (jv == 'center') align = 1;
        if (jv == 'right' || jv == 'end') align = 2;
        final t = buffer.toString().trim();
        if (t.isNotEmpty) parts.add(t);
      }
      if (isFooter && hasPageField) doc.showPageNumber = true;
      if (isFooter) doc.footerAlign = align;
      else doc.headerAlign = align;
      return parts.join('    ');
    }

    for (final child in sectPr.children.whereType<XmlElement>()) {
      if (child.name.local != 'headerReference' && child.name.local != 'footerReference') continue;
      final rid = _attrVal(child, 'id') ?? _attrVal(child, 'r:id');
      if (rid == null) continue;
      final target = rels[rid];
      if (target == null) continue;
      final part = target.startsWith('/') ? target.substring(1) : 'word/$target';
      final text = extractText(part, isFooter: child.name.local == 'footerReference');
      if (text == null) continue;
      if (child.name.local == 'headerReference') {
        if (doc.headerText.isEmpty) doc.headerText = text;
      } else {
        if (doc.footerText.isEmpty) doc.footerText = text;
      }
    }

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

    final imageParts = <Map<String, String>>[];
    final mediaExts = <String, String>{};
    var mediaIndex = 0;
    for (final block in doc.blocks) {
      if (block is! ImageBlock) continue;
      mediaIndex++;
      final info = _imageKind(block.bytes);
      final name = 'image$mediaIndex.${info['ext']}';
      final path = 'word/media/$name';
      writer.addBytes(path, block.bytes);
      mediaExts[info['ext']!] = info['mime']!;
      imageParts.add({
        'id': 'rId${imageParts.length + 3}',
        'type': 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/image',
        'target': 'media/$name',
      });
    }
    for (final entry in mediaExts.entries) {
      writer.addDefaultExtension(entry.key, entry.value);
    }

    final hasHeader = doc.headerText.trim().isNotEmpty;
    final hasFooter = doc.footerText.trim().isNotEmpty;
    if (hasHeader) {
      writer.addXmlPart('word/header1.xml', _headerFooterXml(doc.headerText, 'hdr', align: doc.headerAlign),
          'application/vnd.openxmlformats-officedocument.wordprocessingml.header+xml');
    }
    if (hasFooter) {
      writer.addXmlPart(
          'word/footer1.xml',
          _headerFooterXml(doc.footerText, 'ftr',
              pageNumber: doc.showPageNumber, align: doc.footerAlign),
          'application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml');
    }
    writer.addXmlPart(
      'word/document.xml',
      _documentXml(doc, imageParts, hasHeader: hasHeader, hasFooter: hasFooter),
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
      ...imageParts,
      if (hasHeader)
        {
          'id': 'rId100',
          'type': 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/header',
          'target': 'header1.xml',
        },
      if (hasFooter)
        {
          'id': 'rId101',
          'type': 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer',
          'target': 'footer1.xml',
        },
    ]);
    return writer.encode();
  }

  Map<String, String> _imageKind(Uint8List bytes) {
    if (bytes.length > 8 && bytes[0] == 0x89 && bytes[1] == 0x50) {
      return {'ext': 'png', 'mime': 'image/png'};
    }
    if (bytes.length > 3 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
      return {'ext': 'jpeg', 'mime': 'image/jpeg'};
    }
    if (bytes.length > 3 && bytes[0] == 0x47 && bytes[1] == 0x49) {
      return {'ext': 'gif', 'mime': 'image/gif'};
    }
    return {'ext': 'png', 'mime': 'image/png'};
  }

  String _imageXml(ImageBlock image, String rid, int index) {
    final cx = (image.width * 9525).round();
    final cy = (image.height * 9525).round();
    return '<w:p><w:pPr><w:jc w:val="center"/><w:spacing w:before="80" w:after="80"/></w:pPr>'
        '<w:r><w:drawing><wp:inline distT="0" distB="0" distL="0" distR="0">'
        '<wp:extent cx="$cx" cy="$cy"/><wp:effectExtent l="0" t="0" r="0" b="0"/>'
        '<wp:docPr id="$index" name="Picture $index"/>'
        '<wp:cNvGraphicFramePr><a:graphicFrameLocks xmlns:a="$_wNs" noChangeAspect="1"/></wp:cNvGraphicFramePr>'
        '<a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
        '<a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">'
        '<pic:nvPicPr><pic:cNvPr id="$index" name="Picture $index"/><pic:cNvPicPr/></pic:nvPicPr>'
        '<pic:blipFill><a:blip r:embed="$rid"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
        '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$cx" cy="$cy"/></a:xfrm>'
        '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr>'
        '</pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>';
  }

  String _documentXml(TextDocument doc, List<Map<String, String>> imageParts,
      {bool hasHeader = false, bool hasFooter = false}) {
    final buffer = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<w:document xmlns:w="$_wNs" xmlns:r="$_rNs" '
          'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
          'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
          'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"><w:body>');

    var imageIndex = 0;
    for (final block in doc.blocks) {
      if (block is ParagraphBlock) {
        buffer.write(_paragraphXml(block, doc));
      } else if (block is TableBlock) {
        buffer.write(_tableXml(block));
      } else if (block is ImageBlock) {
        if (imageIndex < imageParts.length) {
          imageIndex++;
          buffer.write(_imageXml(block, imageParts[imageIndex - 1]['id']!, imageIndex));
        }
      }
    }

    final setup = doc.pageSetup;
    final w = Units.ptToPx(0) + setup.widthPt; // widthPt is already in points
    final h = setup.heightPt;
    buffer.write('<w:sectPr>');
    if (hasHeader) buffer.write('<w:headerReference w:type="default" r:id="rId100"/>');
    if (hasFooter) buffer.write('<w:footerReference w:type="default" r:id="rId101"/>');
    buffer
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
    if (block.bottomBorderColor != null && block.bottomBorderWidthPt > 0) {
      final sz = (block.bottomBorderWidthPt * 8).round().clamp(2, 96);
      final sp = block.bottomBorderSpacePt.round().clamp(0, 31);
      pPr.write('<w:pBdr><w:bottom w:val="single" w:sz="$sz" w:space="$sp" '
          'w:color="${colorHex(block.bottomBorderColor)}"/></w:pBdr>');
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
    var columnCount = 0;
    for (final row in table.rows) {
      var n = 0;
      for (final c in row) {
        n += c.colSpan < 1 ? 1 : c.colSpan;
      }
      if (n > columnCount) columnCount = n;
    }
    if (columnCount < 1) columnCount = 1;
    final widths = table.columnWidthsPt != null && table.columnWidthsPt!.isNotEmpty
        ? table.columnWidthsPt!
        : List<double>.filled(columnCount, 4680 / columnCount);
    for (var c = 0; c < columnCount; c++) {
      final w = c < widths.length ? widths[c] : 4680 / columnCount;
      buffer.write('<w:gridCol w:w="${(w * 20).round()}"/>');
    }
    buffer.write('</w:tblGrid>');
    final repeatRows = table.headerRowCount > 0
        ? table.headerRowCount
        : (table.headerRow ? 1 : 0);
    for (var r = 0; r < table.rows.length; r++) {
      buffer.write('<w:tr>${r < repeatRows ? '<w:trPr><w:tblHeader/></w:trPr>' : ''}');
      final row = table.rows[r];
      var col = 0;
      for (final cell in row) {
        final span = cell.colSpan < 1 ? 1 : cell.colSpan;
        var cellWidth = 0.0;
        for (var k = 0; k < span; k++) {
          final idx = col + k;
          cellWidth += idx < widths.length ? widths[idx] : 4680 / columnCount;
        }
        col += span;
        final isHeader = r == 0 && table.headerRow;
        final fill = cell.covered ? null : (cell.fill ?? (isHeader ? 0xFFEDF2FB : null));
        final jc = cell.align == 1 ? 'center' : (cell.align == 2 ? 'right' : 'left');
        buffer.write('<w:tc><w:tcPr><w:tcW w:w="${(cellWidth * 20).round()}" w:type="dxa"/>');
        if (span > 1) buffer.write('<w:gridSpan w:val="$span"/>');
        if (cell.covered) {
          buffer.write('<w:vMerge/>');
        } else if (cell.rowSpan > 1) {
          buffer.write('<w:vMerge w:val="restart"/>');
        }
        if (fill != null) {
          buffer.write('<w:shd w:val="clear" w:color="auto" w:fill="${colorHex(fill)}"/>');
        }
        buffer.write('</w:tcPr><w:p><w:pPr><w:jc w:val="$jc"/><w:spacing w:after="0"/></w:pPr>');
        if (!cell.covered) {
          final lines = cell.text.split('\n');
          for (var li = 0; li < lines.length; li++) {
            if (li > 0) buffer.write('<w:r><w:br/></w:r>');
            final rPr = StringBuffer('<w:rPr>');
            if (cell.bold || isHeader) rPr.write('<w:b/>');
            if (cell.color != null) rPr.write('<w:color w:val="${colorHex(cell.color)}"/>');
            rPr.write('<w:sz w:val="21"/></w:rPr>');
            buffer.write('<w:r>$rPr<w:t xml:space="preserve">${esc(lines[li])}</w:t></w:r>');
          }
        }
        buffer.write('</w:p></w:tc>');
      }
      buffer.write('</w:tr>');
    }
    buffer.write('</w:tbl>');
    return buffer.toString();
  }

  String _headerFooterXml(String text, String tag,
      {bool pageNumber = false, int align = 0}) {
    final jc = align == 1 ? 'center' : (align == 2 ? 'right' : 'left');
    final buffer = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<w:$tag xmlns:w="$_wNs" xmlns:r="$_rNs"><w:p><w:pPr><w:jc w:val="$jc"/></w:pPr>')
      ..write('<w:r><w:rPr><w:rFonts w:ascii="微软雅黑" w:eastAsia="微软雅黑" w:hAnsi="微软雅黑"/>'
          '<w:color w:val="7F8697"/><w:sz w:val="18"/></w:rPr>')
      ..write('<w:t xml:space="preserve">${esc(text)}</w:t></w:r></w:p>');
    if (pageNumber) {
      buffer
        ..write('<w:p><w:pPr><w:jc w:val="right"/></w:pPr>')
        ..write('<w:r><w:rPr><w:rFonts w:ascii="微软雅黑" w:eastAsia="微软雅黑" w:hAnsi="微软雅黑"/>'
            '<w:color w:val="7F8697"/><w:sz w:val="18"/></w:rPr>')
        ..write('<w:fldChar w:fldCharType="begin"/></w:r>')
        ..write('<w:r><w:instrText xml:space="preserve"> PAGE </w:instrText></w:r>')
        ..write('<w:r><w:fldChar w:fldCharType="end"/></w:r></w:p>');
    }
    buffer.write('</w:$tag>');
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


class _StyleDef {
  String? basedOn;
  CharFormat run = CharFormat.empty;
  double? spaceBeforePt;
  double? spaceAfterPt;
  double? lineHeight;
  double? indentLeftPt;
  double? firstLineIndentPt;
  String? numId;
  int? listLevel;
  int? align;
  bool? pageBreakBefore;
  int? bottomBorderColor;
  double? bottomBorderWidthPt;
  double? bottomBorderSpacePt;
}

class _DocxStyles {
  final Map<String, String> names = <String, String>{};
  final Map<String, String> styleNumIds = <String, String>{};
  final Map<String, Map<int, String>> numFormats = <String, Map<int, String>>{};
  final Map<String, _StyleDef> defs = <String, _StyleDef>{};
  final Map<String, _StyleDef> _cache = <String, _StyleDef>{};
  CharFormat defaultRun = CharFormat.empty;
  double? defaultSpaceBefore;
  double? defaultSpaceAfter;
  double? defaultLineHeight;
  String? majorLatin;
  String? majorEa;
  String? minorLatin;
  String? minorEa;

  /// Merges style inheritance (basedOn chain). Child values win; boolean flags
  /// accumulate like Word does for inherited character properties.
  CharFormat inheritChar(CharFormat base, CharFormat? overlay) {
    if (overlay == null) return base;
    return CharFormat(
      fontFamily: overlay.fontFamily ?? base.fontFamily,
      fontSize: overlay.fontSize ?? base.fontSize,
      bold: base.bold || overlay.bold,
      italic: base.italic || overlay.italic,
      underline: base.underline || overlay.underline,
      strike: base.strike || overlay.strike,
      color: overlay.color ?? base.color,
      highlight: overlay.highlight ?? base.highlight,
      superscript: base.superscript || overlay.superscript,
      subscript: base.subscript || overlay.subscript,
    );
  }

  _StyleDef resolve(String? id) {
    if (id == null) return _StyleDef();
    final cached = _cache[id];
    if (cached != null) return cached;
    final direct = defs[id];
    if (direct == null) return _cache[id] = _StyleDef();
    final chain = <_StyleDef>[];
    final seen = <String>{};
    String? cursor = id;
    while (cursor != null && defs.containsKey(cursor) && seen.add(cursor)) {
      final d = defs[cursor]!;
      chain.add(d);
      cursor = d.basedOn;
    }
    final out = _StyleDef();
    for (final d in chain.reversed) {
      out.run = inheritChar(out.run, d.run);
      out.spaceBeforePt = d.spaceBeforePt ?? out.spaceBeforePt;
      out.spaceAfterPt = d.spaceAfterPt ?? out.spaceAfterPt;
      out.lineHeight = d.lineHeight ?? out.lineHeight;
      out.indentLeftPt = d.indentLeftPt ?? out.indentLeftPt;
      out.firstLineIndentPt = d.firstLineIndentPt ?? out.firstLineIndentPt;
      out.numId = d.numId ?? out.numId;
      out.listLevel = d.listLevel ?? out.listLevel;
      out.align = d.align ?? out.align;
      out.pageBreakBefore = d.pageBreakBefore ?? out.pageBreakBefore;
      out.bottomBorderColor = d.bottomBorderColor ?? out.bottomBorderColor;
      out.bottomBorderWidthPt = d.bottomBorderWidthPt ?? out.bottomBorderWidthPt;
      out.bottomBorderSpacePt = d.bottomBorderSpacePt ?? out.bottomBorderSpacePt;
    }
    return _cache[id] = out;
  }
}
