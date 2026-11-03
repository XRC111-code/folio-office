import 'dart:math' as math;
import 'dart:typed_data';

import 'package:xml/xml.dart';

import '../../core/document.dart';
import '../../core/filter.dart';
import '../../core/io/ooxml_package.dart';
import '../../core/units.dart';
import '../../model/slide/presentation.dart';
import 'docx_filter.dart' show esc, colorHex;

const _aNs = 'http://schemas.openxmlformats.org/drawingml/2006/main';
const _pNs = 'http://schemas.openxmlformats.org/presentationml/2006/main';
const _rNs2 = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';

/// PPTX (PresentationML) import/export filter.
class PptxFilter extends OfficeFilter {
  @override
  OfficeFormat get format => const OfficeFormat(
        id: 'ooxml.pptx',
        name: 'PowerPoint 演示文稿',
        extension: 'pptx',
        mime: 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
        kind: DocKind.slide,
        description: 'Office Open XML 演示文稿',
      );

  @override
  int match(FileProbe probe) {
    var score = super.match(probe);
    if (probe.extension == 'pptx') score += 10;
    return score;
  }

  // ---------------------------------------------------------------------------
  // Import
  // ---------------------------------------------------------------------------

  @override
  Future<OfficeDocument> importDocument(FileProbe probe) async {
    final pkg = probe.package;
    if (pkg == null) throw const FormatException('文件不是有效的 OOXML 包');
    final presentationXml = pkg.readXml('ppt/presentation.xml');
    if (presentationXml == null) throw const FormatException('缺少 ppt/presentation.xml');

    final presentation = Presentation(title: probe.baseName);

    final sldSz = _first(presentationXml.rootElement, 'sldSz');
    if (sldSz != null) {
      final cx = double.tryParse(_attr(sldSz, 'cx') ?? '');
      final cy = double.tryParse(_attr(sldSz, 'cy') ?? '');
      if (cx != null && cy != null && cx > 0 && cy > 0) {
        presentation.width = Units.emuToPx(cx);
        presentation.height = Units.emuToPx(cy);
      }
    }

    final rels = pkg.readXml('ppt/_rels/presentation.xml.rels');
    final targets = <String, String>{};
    if (rels != null) {
      for (final rel in rels.rootElement.children.whereType<XmlElement>()) {
        if (rel.name.local != 'Relationship') continue;
        final id = rel.getAttribute('Id');
        final target = rel.getAttribute('Target');
        if (id != null && target != null) targets[id] = target;
      }
    }

    final slideIds = <String>[];
    for (final el in presentationXml.rootElement.descendants.whereType<XmlElement>()) {
      if (el.name.local == 'sldId') {
        final rid = _attr(el, 'id');
        if (rid != null && targets.containsKey(rid)) slideIds.add(targets[rid]!);
      }
    }
    if (slideIds.isEmpty) {
      final parts = pkg.partsMatching(RegExp(r'^ppt/slides/slide\d+\.xml$'));
      slideIds.addAll(parts.map((p) => p.replaceFirst('ppt/', '')));
    }

    presentation.slides.clear();
    var index = 0;
    for (final target in slideIds) {
      final path = target.startsWith('/') ? target.substring(1) : 'ppt/$target';
      final slideXml = pkg.readXml(path);
      if (slideXml == null) continue;
      presentation.slides.add(_readSlide(slideXml, index++, presentation));
    }
    if (presentation.slides.isEmpty) presentation.slides.add(Slide(id: 'sl1', layout: SlideLayout.blank));
    presentation.selectedIndex = 0;
    presentation.clearHistory();
    return presentation;
  }

  Slide _readSlide(XmlDocument doc, int index, Presentation presentation) {
    final slide = Slide(id: 'sl${index + 1}', layout: SlideLayout.blank);
    final spTree = _first(doc.rootElement, 'spTree');
    final container = spTree ?? doc.rootElement;
    var shapeIndex = 0;

    for (final sp in container.children.whereType<XmlElement>()) {
      if (sp.name.local != 'sp') continue;
      shapeIndex++;
      final spPr = _child(sp, 'spPr');
      final xfrm = spPr == null ? null : _child(spPr, 'xfrm');
      final off = xfrm == null ? null : _child(xfrm, 'off');
      final ext = xfrm == null ? null : _child(xfrm, 'ext');

      // Placeholders normally inherit their box from the slide layout, so a
      // slide written by PowerPoint often has no <a:xfrm> at all.
      final nvSpPr = _child(sp, 'nvSpPr');
      final nvPr = nvSpPr == null ? null : _child(nvSpPr, 'nvPr');
      final ph = nvPr == null ? null : _child(nvPr, 'ph');
      final phType = ph == null ? 'body' : (_attr(ph, 'type') ?? 'body');
      if (phType == 'dt' || phType == 'ftr' || phType == 'sldNum') continue;

      // Fallback boxes are expressed in EMU as well, because the shape is built
      // from EMU below.
      final slideW = Units.pxToEmu(presentation.width);
      final slideH = Units.pxToEmu(presentation.height);
      var x = off == null ? 0.0 : (double.tryParse(_attr(off, 'x') ?? '0') ?? 0);
      var y = off == null ? 0.0 : (double.tryParse(_attr(off, 'y') ?? '0') ?? 0);
      var cx = ext == null ? 0.0 : (double.tryParse(_attr(ext, 'cx') ?? '0') ?? 0);
      var cy = ext == null ? 0.0 : (double.tryParse(_attr(ext, 'cy') ?? '0') ?? 0);
      if (xfrm == null || cx <= 0 || cy <= 0) {
        switch (phType) {
          case 'title':
          case 'ctrTitle':
            x = slideW * 0.08;
            y = slideH * 0.07;
            cx = slideW * 0.84;
            cy = slideH * 0.17;
            break;
          case 'subTitle':
            x = slideW * 0.12;
            y = slideH * 0.46;
            cx = slideW * 0.76;
            cy = slideH * 0.22;
            break;
          default:
            x = slideW * 0.08;
            y = slideH * 0.28;
            cx = slideW * 0.84;
            cy = slideH * 0.6;
        }
      }

      final prstGeom = spPr == null ? null : _child(spPr, 'prstGeom');
      final prst = prstGeom == null ? 'rect' : (_attr(prstGeom, 'prst') ?? 'rect');
      ShapeKind kind;
      switch (prst) {
        case 'ellipse':
          kind = ShapeKind.ellipse;
          break;
        case 'roundRect':
          kind = ShapeKind.roundRect;
          break;
        case 'line':
          kind = ShapeKind.line;
          break;
        default:
          kind = ShapeKind.rectangle;
      }

      int? fill;
      int? lineColor;
      if (spPr != null) {
        for (final child in spPr.children.whereType<XmlElement>()) {
          if (child.name.local == 'solidFill') {
            final color = _srgb(child);
            if (color != null) fill = color;
          } else if (child.name.local == 'ln') {
            final sf = _child(child, 'solidFill');
            if (sf != null) lineColor = _srgb(sf);
          }
        }
      }

      // Text body
      String text = '';
      double fontSize = phType == 'title' || phType == 'ctrTitle'
          ? 36
          : (phType == 'subTitle' ? 22 : 20);
      bool bold = false;
      bool italic = false;
      bool underline = false;
      int color = 0xFF202124;
      int align = 0;
      // OOXML defaults to top-anchored text; the shape model uses 0=center,
      // 1=top, 2=bottom.
      int anchor = 1;
      bool bullet = false;
      String? fontFamily;
      final txBody = _child(sp, 'txBody');
      if (txBody != null) {
        final bodyPr = _child(txBody, 'bodyPr');
        if (bodyPr != null) {
          final a = _attr(bodyPr, 'anchor');
          if (a == 't') anchor = 1;
          if (a == 'b') anchor = 2;
          if (a == 'ctr') anchor = 0;
        }
        final paragraphs = <String>[];
        var first = true;
        for (final p in txBody.children.whereType<XmlElement>()) {
          if (p.name.local != 'p') continue;
          final pPr = _child(p, 'pPr');
          if (pPr != null) {
            final algn = _attr(pPr, 'algn');
            if (algn == 'ctr') align = 1;
            if (algn == 'r') align = 2;
            if (algn == 'just') align = 3;
            if (_child(pPr, 'buChar') != null || _child(pPr, 'buAutoNum') != null) bullet = true;
          }
          final buffer = StringBuffer();
          for (final r in p.children.whereType<XmlElement>()) {
            if (r.name.local == 'r') {
              final rPr = _child(r, 'rPr');
              if (first && rPr != null) {
                final sz = double.tryParse(_attr(rPr, 'sz') ?? '');
                if (sz != null) fontSize = sz / 100;
                bold = _attr(rPr, 'b') == '1';
                italic = _attr(rPr, 'i') == '1';
                underline = _attr(rPr, 'u') == 'sng' || _attr(rPr, 'u') == '1';
                final sf = _child(rPr, 'solidFill');
                if (sf != null) {
                  final c = _srgb(sf);
                  if (c != null) color = c;
                }
                final latin = _child(rPr, 'latin');
                if (latin != null) fontFamily = _attr(latin, 'typeface');
                first = false;
              }
              for (final t in r.children.whereType<XmlElement>()) {
                if (t.name.local == 't') buffer.write(t.innerText);
              }
            } else if (r.name.local == 'br') {
              buffer.write('\n');
            } else if (r.name.local == 'fld') {
              for (final t in r.descendants.whereType<XmlElement>()) {
                if (t.name.local == 't') buffer.write(t.innerText);
              }
            }
          }
          paragraphs.add(buffer.toString());
        }
        text = paragraphs.join('\n');
      }

      if (text.trim().isEmpty && fill == null && lineColor == null && kind == ShapeKind.rectangle) {
        continue;
      }

      slide.shapes.add(SlideShape(
        id: 'sp$shapeIndex',
        kind: text.trim().isNotEmpty && fill == null ? ShapeKind.text : kind,
        x: Units.emuToPx(x),
        y: Units.emuToPx(y),
        width: math.max(24, Units.emuToPx(cx)),
        height: math.max(20, Units.emuToPx(cy)),
        text: text,
        fontFamily: fontFamily ?? '微软雅黑',
        fontSize: fontSize,
        bold: bold,
        italic: italic,
        underline: underline,
        color: color,
        align: align,
        anchor: anchor,
        fill: fill,
        lineColor: lineColor,
        bullet: bullet,
      ));
    }
    if (slide.shapes.isEmpty) slide.layout = SlideLayout.blank;
    return slide;
  }

  // ---------------------------------------------------------------------------
  // Export
  // ---------------------------------------------------------------------------

  @override
  Future<Uint8List> exportDocument(OfficeDocument document) async {
    final presentation = document as Presentation;
    final writer = OoxmlWriter();

    final slideRelIds = <String>[];
    for (var i = 0; i < presentation.slides.length; i++) {
      final id = 'rId${i + 2}';
      slideRelIds.add(id);
      writer.addXmlPart(
        'ppt/slides/slide${i + 1}.xml',
        _slideXml(presentation.slides[i], presentation),
        'application/vnd.openxmlformats-officedocument.presentationml.slide+xml',
      );
      writer.addRelationships('ppt/slides/_rels/slide${i + 1}.xml.rels', [
        {
          'id': 'rId1',
          'type': 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout',
          'target': '../slideLayouts/slideLayout1.xml',
        },
      ]);
    }

    writer.addXmlPart(
      'ppt/presentation.xml',
      _presentationXml(presentation, slideRelIds),
      'application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml',
    );
    writer.addXmlPart(
      'ppt/slideMasters/slideMaster1.xml',
      _masterXml(),
      'application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml',
    );
    writer.addXmlPart(
      'ppt/slideLayouts/slideLayout1.xml',
      _layoutXml(),
      'application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml',
    );
    writer.addXmlPart(
      'ppt/theme/theme1.xml',
      _themeXml(),
      'application/vnd.openxmlformats-officedocument.theme+xml',
    );
    writer.addXmlPart(
      'docProps/core.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
      'xmlns:dc="http://purl.org/dc/elements/1.1/">'
      '<dc:title>${esc(presentation.title)}</dc:title><dc:creator>Folio Office</dc:creator></cp:coreProperties>',
      'application/vnd.openxmlformats-package.core-properties+xml',
    );

    writer.addRelationships('_rels/.rels', [
      {
        'id': 'rId1',
        'type': 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument',
        'target': 'ppt/presentation.xml',
      },
      {
        'id': 'rId2',
        'type': 'http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties',
        'target': 'docProps/core.xml',
      },
    ]);
    writer.addRelationships('ppt/_rels/presentation.xml.rels', [
      {
        'id': 'rId1',
        'type': 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster',
        'target': 'slideMasters/slideMaster1.xml',
      },
      for (var i = 0; i < slideRelIds.length; i++)
        {
          'id': slideRelIds[i],
          'type': 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide',
          'target': 'slides/slide${i + 1}.xml',
        },
    ]);
    writer.addRelationships('ppt/slideMasters/_rels/slideMaster1.xml.rels', [
      {
        'id': 'rId1',
        'type': 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout',
        'target': '../slideLayouts/slideLayout1.xml',
      },
      {
        'id': 'rId2',
        'type': 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme',
        'target': '../theme/theme1.xml',
      },
    ]);
    writer.addRelationships('ppt/slideLayouts/_rels/slideLayout1.xml.rels', [
      {
        'id': 'rId1',
        'type': 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster',
        'target': '../slideMasters/slideMaster1.xml',
      },
    ]);
    return writer.encode();
  }

  String _presentationXml(Presentation presentation, List<String> rIds) {
    final buffer = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<p:presentation xmlns:a="$_aNs" xmlns:r="$_rNs2" xmlns:p="$_pNs">')
      ..write('<p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst>')
      ..write('<p:sldIdLst>');
    for (var i = 0; i < rIds.length; i++) {
      buffer.write('<p:sldId id="${256 + i}" r:id="${rIds[i]}"/>');
    }
    buffer
      ..write('</p:sldIdLst>')
      ..write('<p:sldSz cx="${Units.pxToEmu(presentation.width)}" cy="${Units.pxToEmu(presentation.height)}"/>')
      ..write('<p:notesSz cx="6858000" cy="9144000"/>')
      ..write('</p:presentation>');
    return buffer.toString();
  }

  String _slideXml(Slide slide, Presentation presentation) {
    final buffer = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<p:sld xmlns:a="$_aNs" xmlns:r="$_rNs2" xmlns:p="$_pNs"><p:cSld>')
      ..write('<p:bg><p:bgPr><a:solidFill><a:srgbClr val="${colorHex(slide.background)}"/></a:solidFill>'
          '<a:effectLst/></p:bgPr></p:bg>');
    buffer.write('<p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
        '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/>'
        '<a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>');
    var id = 2;
    for (final shape in slide.shapes) {
      buffer.write(_shapeXml(shape, id++));
    }
    // spTree lives inside cSld; clrMapOvr follows it at slide level.
    buffer.write('</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>');
    return buffer.toString();
  }

  String _shapeXml(SlideShape shape, int id) {
    final prst = shape.kind == ShapeKind.ellipse
        ? 'ellipse'
        : shape.kind == ShapeKind.roundRect
            ? 'roundRect'
            : shape.kind == ShapeKind.line
                ? 'line'
                : 'rect';
    final buffer = StringBuffer('<p:sp><p:nvSpPr>'
        '<p:cNvPr id="$id" name="${esc(shape.text.isEmpty ? 'Shape $id' : shape.text.split('\n').first)}"/>'
        '<p:cNvSpPr${shape.kind == ShapeKind.text ? ' txBox="1"' : ''}/><p:nvPr/></p:nvSpPr>');
    buffer.write('<p:spPr><a:xfrm><a:off x="${Units.pxToEmu(shape.x)}" y="${Units.pxToEmu(shape.y)}"/>'
        '<a:ext cx="${Units.pxToEmu(math.max(1, shape.width))}" cy="${Units.pxToEmu(math.max(1, shape.height))}"/>'
        '</a:xfrm><a:prstGeom prst="$prst"><a:avLst/></a:prstGeom>');
    if (shape.fill != null) {
      buffer.write('<a:solidFill><a:srgbClr val="${colorHex(shape.fill)}"/></a:solidFill>');
    } else {
      buffer.write('<a:noFill/>');
    }
    if (shape.kind == ShapeKind.line) {
      buffer.write('<a:ln w="${(shape.lineWidth * 12700).round()}"><a:solidFill>'
          '<a:srgbClr val="${colorHex(shape.lineColor ?? 0xFF202124)}"/></a:solidFill></a:ln>');
    } else if (shape.lineColor != null) {
      buffer.write('<a:ln w="${(shape.lineWidth * 12700).round()}"><a:solidFill>'
          '<a:srgbClr val="${colorHex(shape.lineColor)}"/></a:solidFill></a:ln>');
    } else {
      buffer.write('<a:ln><a:noFill/></a:ln>');
    }
    buffer.write('</p:spPr>');

    buffer.write('<p:txBody><a:bodyPr wrap="square"');
    if (shape.anchor == 1) buffer.write(' anchor="t"');
    if (shape.anchor == 2) buffer.write(' anchor="b"');
    buffer.write('/><a:lstStyle/>');
    for (final line in shape.text.split('\n')) {
      buffer.write('<a:p><a:pPr');
      if (shape.align == 1) buffer.write(' algn="ctr"');
      if (shape.align == 2) buffer.write(' algn="r"');
      if (shape.align == 3) buffer.write(' algn="just"');
      if (shape.bullet) buffer.write(' marL="285750" indent="-285750"');
      buffer.write('>');
      if (shape.bullet) buffer.write('<a:buChar char="•"/>');
      buffer.write('<a:lnSpc><a:spcPct val="${(shape.lineSpacing * 100000).round()}"/></a:lnSpc>');
      buffer.write('</a:pPr>');
      if (line.isNotEmpty) {
        buffer.write('<a:r><a:rPr lang="zh-CN" sz="${(shape.fontSize * 100).round()}"');
        if (shape.bold) buffer.write(' b="1"');
        if (shape.italic) buffer.write(' i="1"');
        if (shape.underline) buffer.write(' u="sng"');
        buffer.write('><a:solidFill><a:srgbClr val="${colorHex(shape.color)}"/></a:solidFill>'
            '<a:latin typeface="${esc(shape.fontFamily)}"/>'
            '<a:ea typeface="${esc(shape.fontFamily)}"/></a:rPr>'
            '<a:t>${esc(line)}</a:t></a:r>');
      } else {
        buffer.write('<a:endParaRPr lang="zh-CN" sz="${(shape.fontSize * 100).round()}"/>');
      }
      buffer.write('</a:p>');
    }
    buffer.write('</p:txBody></p:sp>');
    return buffer.toString();
  }

  String _masterXml() => '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<p:sldMaster xmlns:a="$_aNs" xmlns:r="$_rNs2" xmlns:p="$_pNs">'
      '<p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
      '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/>'
      '<a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr></p:spTree></p:cSld>'
      '<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" '
      'accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>'
      '<p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst>'
      '<p:txStyles><p:titleStyle><a:lvl1pPr><a:defRPr sz="4400" b="1"/></a:lvl1pPr></p:titleStyle>'
      '<p:bodyStyle><a:lvl1pPr><a:defRPr sz="2000"/></a:lvl1pPr></p:bodyStyle>'
      '<p:otherStyle><a:lvl1pPr><a:defRPr sz="1800"/></a:lvl1pPr></p:otherStyle></p:txStyles>'
      '</p:sldMaster>';

  String _layoutXml() => '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<p:sldLayout xmlns:a="$_aNs" xmlns:r="$_rNs2" xmlns:p="$_pNs" type="blank" preserve="1">'
      '<p:cSld name="Blank"><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/>'
      '</p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/>'
      '<a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr></p:spTree></p:cSld>'
      '<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>';

  String _themeXml() => '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<a:theme xmlns:a="$_aNs" name="Folio">'
      '<a:themeElements>'
      '<a:clrScheme name="Folio">'
      '<a:dk1><a:srgbClr val="000000"/></a:dk1><a:lt1><a:srgbClr val="FFFFFF"/></a:lt1>'
      '<a:dk2><a:srgbClr val="10233F"/></a:dk2><a:lt2><a:srgbClr val="F4F7FC"/></a:lt2>'
      '<a:accent1><a:srgbClr val="1B6FF3"/></a:accent1><a:accent2><a:srgbClr val="13A05A"/></a:accent2>'
      '<a:accent3><a:srgbClr val="F2994A"/></a:accent3><a:accent4><a:srgbClr val="EB5757"/></a:accent4>'
      '<a:accent5><a:srgbClr val="9B51E0"/></a:accent5><a:accent6><a:srgbClr val="2D9CDB"/></a:accent6>'
      '<a:hlink><a:srgbClr val="1B6FF3"/></a:hlink><a:folHlink><a:srgbClr val="7B61FF"/></a:folHlink>'
      '</a:clrScheme>'
      '<a:fontScheme name="Folio">'
      '<a:majorFont><a:latin typeface="微软雅黑"/><a:ea typeface="微软雅黑"/><a:cs typeface=""/></a:majorFont>'
      '<a:minorFont><a:latin typeface="微软雅黑"/><a:ea typeface="微软雅黑"/><a:cs typeface=""/></a:minorFont>'
      '</a:fontScheme>'
      '<a:fmtScheme name="Folio">'
      '<a:fillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'
      '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'
      '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:fillStyleLst>'
      '<a:lnStyleLst><a:ln w="6350"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln>'
      '<a:ln w="12700"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln>'
      '<a:ln w="19050"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln></a:lnStyleLst>'
      '<a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle>'
      '<a:effectStyle><a:effectLst/></a:effectStyle><a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst>'
      '<a:bgFillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'
      '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'
      '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:bgFillStyleLst>'
      '</a:fmtScheme></a:themeElements></a:theme>';

  // ---------------------------------------------------------------------------
  // XML helpers
  // ---------------------------------------------------------------------------

  static XmlElement? _child(XmlElement parent, String local) {
    for (final child in parent.children.whereType<XmlElement>()) {
      if (child.name.local == local) return child;
    }
    return null;
  }

  static XmlElement? _first(XmlElement root, String local) {
    for (final el in root.descendants.whereType<XmlElement>()) {
      if (el.name.local == local) return el;
    }
    return null;
  }

  static String? _attr(XmlElement element, String local) {
    for (final attr in element.attributes) {
      if (attr.name.local == local) return attr.value;
    }
    return null;
  }

  static int? _srgb(XmlElement element) {
    for (final el in element.descendants.whereType<XmlElement>()) {
      if (el.name.local == 'srgbClr') {
        final val = _attr(el, 'val');
        if (val != null && RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(val)) {
          return 0xFF000000 | int.parse(val, radix: 16);
        }
      }
    }
    return null;
  }
}
