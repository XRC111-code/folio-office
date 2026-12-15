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

    final theme = _readTheme(pkg);
    presentation.slides.clear();
    var index = 0;
    for (final target in slideIds) {
      final path = target.startsWith('/') ? target.substring(1) : 'ppt/$target';
      final slideXml = pkg.readXml(path);
      if (slideXml == null) continue;
      final dir = path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';
      final base = path.substring(path.lastIndexOf('/') + 1);
      final relPath = dir.isEmpty ? '_rels/$base.rels' : '$dir/_rels/$base.rels';
      final relTargets = <String, String>{};
      final relDoc = pkg.readXml(relPath);
      if (relDoc != null) {
        for (final rel in relDoc.rootElement.children.whereType<XmlElement>()) {
          if (rel.name.local != 'Relationship') continue;
          final id = rel.getAttribute('Id');
          final t = rel.getAttribute('Target');
          if (id != null && t != null) relTargets[id] = t;
        }
      }
      presentation.slides.add(_readSlide(slideXml, index++, presentation,
          pkg: pkg, slideDir: dir, relTargets: relTargets, theme: theme));
    }
    if (presentation.slides.isEmpty) presentation.slides.add(Slide(id: 'sl1', layout: SlideLayout.blank));
    presentation.selectedIndex = 0;
    presentation.clearHistory();
    return presentation;
  }

  Slide _readSlide(
    XmlDocument doc,
    int index,
    Presentation presentation, {
    OoxmlPackage? pkg,
    String slideDir = 'ppt/slides',
    Map<String, String> relTargets = const {},
    Map<String, int> theme = const {},
  }) {
    final slide = Slide(id: 'sl${index + 1}', layout: SlideLayout.blank);

    // Slide background (p:cSld/p:bg/p:bgPr or p:bgRef).
    final cSld = _child(doc.rootElement, 'cSld');
    final bg = cSld == null ? null : _child(cSld, 'bg');
    if (bg != null) {
      final bgPr = _child(bg, 'bgPr');
      final bgRef = _child(bg, 'bgRef');
      int? color;
      if (bgPr != null) {
        final sf = _child(bgPr, 'solidFill');
        if (sf != null) color = _resolveColor(sf, theme);
      } else if (bgRef != null) {
        color = _resolveColor(bgRef, theme);
      }
      if (color != null) slide.background = color;
    }

    final spTree = _first(doc.rootElement, 'spTree');
    final container = spTree ?? doc.rootElement;
    var shapeIndex = 0;

    for (final sp in container.children.whereType<XmlElement>()) {
      if (sp.name.local == 'pic') {
        _readPicture(slide, sp, pkg, slideDir, relTargets);
        continue;
      }
      if (sp.name.local == 'graphicFrame') {
        _readGraphicFrame(slide, sp, theme);
        continue;
      }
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
            final color = _resolveColor(child, theme);
            if (color != null) fill = color;
          } else if (child.name.local == 'ln') {
            final sf = _child(child, 'solidFill');
            if (sf != null) lineColor = _resolveColor(sf, theme);
          }
        }
      }

      // Rounded-rectangle corner radius: a:avLst/a:gd name="adj" val=1/100000.
      double cornerRadius = 12;
      if (kind == ShapeKind.roundRect && prstGeom != null) {
        final avLst = _child(prstGeom, 'avLst');
        final gd = avLst == null ? null : _child(avLst, 'gd');
        final fmla = (gd == null ? null : _attr(gd, 'fmla')) ?? '';
        final m = RegExp(r'val\s+(-?\d+)').firstMatch(fmla);
        final adj = m == null ? 16667.0 : (double.tryParse(m.group(1)!) ?? 16667.0);
        final minSide = math.min(Units.emuToPx(cx), Units.emuToPx(cy));
        cornerRadius = math.max(0, minSide * adj / 100000);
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
        cornerRadius: cornerRadius,
        bullet: bullet,
      ));
    }
    if (slide.shapes.isEmpty) slide.layout = SlideLayout.blank;
    return slide;
  }

  static Map<String, int> _readTheme(OoxmlPackage pkg) {
    final result = <String, int>{};
    final xml = pkg.readXml('ppt/theme/theme1.xml');
    if (xml == null) return result;
    final clrScheme = _first(xml.rootElement, 'clrScheme');
    if (clrScheme == null) return result;
    for (final slot in clrScheme.children.whereType<XmlElement>()) {
      final color = _resolveColor(slot, const {});
      if (color != null) result[slot.name.local] = color;
    }
    return result;
  }

  static int? _resolveColor(XmlElement element, Map<String, int> theme) {
    for (final el in element.descendants.whereType<XmlElement>()) {
      if (el.name.local == 'srgbClr') {
        final val = _attr(el, 'val');
        if (val != null && RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(val)) {
          return 0xFF000000 | int.parse(val, radix: 16);
        }
      } else if (el.name.local == 'schemeClr') {
        final val = _attr(el, 'val');
        if (val == null) continue;
        final key = _schemeAlias(val);
        final c = theme[key] ?? theme[val];
        if (c != null) return c;
      } else if (el.name.local == 'sysClr') {
        final val = _attr(el, 'lastClr') ?? _attr(el, 'val');
        if (val != null && RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(val)) {
          return 0xFF000000 | int.parse(val, radix: 16);
        }
      }
    }
    return null;
  }

  static String _schemeAlias(String name) {
    switch (name) {
      case 'bg1':
        return 'lt1';
      case 'tx1':
        return 'dk1';
      case 'bg2':
        return 'lt2';
      case 'tx2':
        return 'dk2';
      default:
        return name;
    }
  }

  void _readPicture(
    Slide slide,
    XmlElement pic,
    OoxmlPackage? pkg,
    String slideDir,
    Map<String, String> relTargets,
  ) {
    if (pkg == null) return;
    final spPr = _child(pic, 'spPr');
    final xfrm = spPr == null ? null : _child(spPr, 'xfrm');
    final off = xfrm == null ? null : _child(xfrm, 'off');
    final ext = xfrm == null ? null : _child(xfrm, 'ext');
    if (off == null || ext == null) return;
    final blip = _first(pic, 'blip');
    final embed = blip == null ? null : _attr(blip, 'embed');
    if (embed == null) return;
    final target = relTargets[embed];
    if (target == null) return;
    final resolved = _resolvePartPath(slideDir, target);
    final bytes = pkg.readBytes(resolved);
    if (bytes == null || bytes.isEmpty) return;
    slide.images.add(SlideImage(
      id: 'img${slide.images.length + 1}',
      bytes: bytes,
      x: Units.emuToPx(double.tryParse(_attr(off, 'x') ?? '0') ?? 0),
      y: Units.emuToPx(double.tryParse(_attr(off, 'y') ?? '0') ?? 0),
      width: math.max(1, Units.emuToPx(double.tryParse(_attr(ext, 'cx') ?? '0') ?? 0)),
      height: math.max(1, Units.emuToPx(double.tryParse(_attr(ext, 'cy') ?? '0') ?? 0)),
    ));
  }

  static String _resolvePartPath(String baseDir, String target) {
    if (target.startsWith('/')) return target.substring(1);
    final parts = <String>[];
    if (baseDir.isNotEmpty) parts.addAll(baseDir.split('/'));
    for (final seg in target.split('/')) {
      if (seg.isEmpty || seg == '.') continue;
      if (seg == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else {
        parts.add(seg);
      }
    }
    return parts.join('/');
  }

  void _readGraphicFrame(Slide slide, XmlElement frame, Map<String, int> theme) {
    final tbl = _first(frame, 'tbl');
    if (tbl == null) return;
    final xfrm = _first(frame, 'xfrm');
    final off = xfrm == null ? null : _child(xfrm, 'off');
    final ext = xfrm == null ? null : _child(xfrm, 'ext');
    final colWidths = <double>[];
    for (final gc in tbl.children.whereType<XmlElement>()) {
      if (gc.name.local != 'gridCol') continue;
      colWidths.add(Units.emuToPx(double.tryParse(_attr(gc, 'w') ?? '0') ?? 0));
    }
    final rows = <List<SlideTableCell>>[];
    var totalHeight = 0.0;
    for (final tr in tbl.children.whereType<XmlElement>()) {
      if (tr.name.local != 'tr') continue;
      totalHeight += Units.emuToPx(double.tryParse(_attr(tr, 'h') ?? '0') ?? 0);
      final cells = <SlideTableCell>[];
      for (final tc in tr.children.whereType<XmlElement>()) {
        if (tc.name.local != 'tc') continue;
        final cell = SlideTableCell();
        final tcPr = _child(tc, 'tcPr');
        if (tcPr != null) {
          final sf = _child(tcPr, 'solidFill');
          if (sf != null) cell.fill = _resolveColor(sf, theme);
          final al = _attr(tcPr, 'anchor');
          // Cell vertical anchor is ignored by the simple table renderer.
          if (al == null) {}
        }
        final txBody = _child(tc, 'txBody');
        if (txBody != null) {
          final buffer = StringBuffer();
          var firstPara = true;
          for (final p in txBody.children.whereType<XmlElement>()) {
            if (p.name.local != 'p') continue;
            final pPr = _child(p, 'pPr');
            if (pPr != null && firstPara) {
              final algn = _attr(pPr, 'algn');
              if (algn == 'ctr') cell.align = 1;
              if (algn == 'r') cell.align = 2;
            }
            var paraText = StringBuffer();
            for (final r in p.children.whereType<XmlElement>()) {
              if (r.name.local != 'r') continue;
              final rPr = _child(r, 'rPr');
              if (rPr != null && firstPara && paraText.isEmpty) {
                final sz = double.tryParse(_attr(rPr, 'sz') ?? '');
                if (sz != null) cell.fontSize = sz / 100;
                cell.bold = _attr(rPr, 'b') == '1';
                final sf = _child(rPr, 'solidFill');
                if (sf != null) cell.color = _resolveColor(sf, theme);
              }
              for (final t in r.children.whereType<XmlElement>()) {
                if (t.name.local == 't') paraText.write(t.innerText);
              }
            }
            if (!firstPara) buffer.write('\n');
            buffer.write(paraText.toString());
            firstPara = false;
          }
          cell.text = buffer.toString();
        }
        cells.add(cell);
      }
      rows.add(cells);
    }
    if (rows.isEmpty) return;
    final w = Units.emuToPx(double.tryParse(_attr(ext ?? frame, 'cx') ?? '0') ?? 0);
    var h = Units.emuToPx(double.tryParse(_attr(ext ?? frame, 'cy') ?? '0') ?? 0);
    if (h <= 0) h = totalHeight;
    slide.tables.add(SlideTable(
      id: 'tbl${slide.tables.length + 1}',
      x: Units.emuToPx(double.tryParse(_attr(off ?? frame, 'x') ?? '0') ?? 0),
      y: Units.emuToPx(double.tryParse(_attr(off ?? frame, 'y') ?? '0') ?? 0),
      width: math.max(1, w),
      height: math.max(1, h),
      columnWidths: colWidths,
      rows: rows,
    ));
  }

  // ---------------------------------------------------------------------------
  // Export
  // ---------------------------------------------------------------------------

  @override
  Future<Uint8List> exportDocument(OfficeDocument document) async {
    final presentation = document as Presentation;
    final writer = OoxmlWriter();

    final slideRelIds = <String>[];
    var mediaIndex = 0;
    final mediaExts = <String, String>{};
    for (var i = 0; i < presentation.slides.length; i++) {
      final id = 'rId${i + 2}';
      slideRelIds.add(id);
      final slide = presentation.slides[i];
      final imageRelIds = <String>[];
      final slideRels = <Map<String, String>>[
        {
          'id': 'rId1',
          'type': 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout',
          'target': '../slideLayouts/slideLayout1.xml',
        },
      ];
      for (final image in slide.images) {
        mediaIndex++;
        final info = _imageKind(image.bytes);
        final name = 'image$mediaIndex.${info['ext']}';
        writer.addBytes('ppt/media/$name', image.bytes);
        mediaExts[info['ext']!] = info['mime']!;
        final rid = 'rId${slideRels.length + 1}';
        imageRelIds.add(rid);
        slideRels.add({
          'id': rid,
          'type': 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/image',
          'target': '../media/$name',
        });
      }
      writer.addXmlPart(
        'ppt/slides/slide${i + 1}.xml',
        _slideXml(slide, presentation, imageRelIds),
        'application/vnd.openxmlformats-officedocument.presentationml.slide+xml',
      );
      writer.addRelationships('ppt/slides/_rels/slide${i + 1}.xml.rels', slideRels);
    }
    for (final entry in mediaExts.entries) {
      writer.addDefaultExtension(entry.key, entry.value);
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

  String _pictureXml(SlideImage image, String rid, int id) {
    return '<p:pic><p:nvPicPr><p:cNvPr id="$id" name="Picture $id"/>'
        '<p:cNvPicPr><a:picLocks noChangeAspect="1"/></p:cNvPicPr><p:nvPr/></p:nvPicPr>'
        '<p:blipFill><a:blip r:embed="$rid"/><a:stretch><a:fillRect/></a:stretch></p:blipFill>'
        '<p:spPr><a:xfrm><a:off x="${Units.pxToEmu(image.x)}" y="${Units.pxToEmu(image.y)}"/>'
        '<a:ext cx="${Units.pxToEmu(math.max(1, image.width))}" cy="${Units.pxToEmu(math.max(1, image.height))}"/>'
        '</a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr></p:pic>';
  }

  String _tableXml(SlideTable table, int id) {
    final cols = table.columnWidths.isEmpty
        ? table.rows.fold<int>(1, (a, r) => math.max(a, r.length))
        : table.columnWidths.length;
    final widths = <double>[
      for (var c = 0; c < cols; c++)
        c < table.columnWidths.length && table.columnWidths[c] > 0
            ? table.columnWidths[c]
            : table.width / cols,
    ];
    final rowHeight = table.rows.isEmpty ? table.height : table.height / table.rows.length;
    final buffer = StringBuffer('<p:graphicFrame><p:nvGraphicFramePr>'
        '<p:cNvPr id="$id" name="Table $id"/>'
        '<p:cNvGraphicFramePr><a:graphicFrameLocks noGrp="1"/></p:cNvGraphicFramePr><p:nvPr/>'
        '</p:nvGraphicFramePr><p:xfrm><a:off x="${Units.pxToEmu(table.x)}" y="${Units.pxToEmu(table.y)}"/>'
        '<a:ext cx="${Units.pxToEmu(math.max(1, table.width))}" cy="${Units.pxToEmu(math.max(1, table.height))}"/>'
        '</p:xfrm><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/table">'
        '<a:tbl><a:tblPr firstRow="1"/><a:tblGrid>');
    for (final w in widths) {
      buffer.write('<a:gridCol w="${Units.pxToEmu(w)}"/>');
    }
    buffer.write('</a:tblGrid>');
    for (var r = 0; r < table.rows.length; r++) {
      buffer.write('<a:tr h="${Units.pxToEmu(rowHeight)}">');
      for (var c = 0; c < cols; c++) {
        final cell = c < table.rows[r].length ? table.rows[r][c] : SlideTableCell();
        final algn = cell.align == 1 ? ' algn="ctr"' : (cell.align == 2 ? ' algn="r"' : '');
        buffer.write('<a:tc><a:txBody><a:bodyPr/><a:lstStyle/><a:p><a:pPr$algn/>');
        if (cell.text.isNotEmpty) {
          buffer.write('<a:r><a:rPr lang="zh-CN" sz="${(cell.fontSize * 100).round()}"'
              '${cell.bold ? ' b="1"' : ''}>'
              '<a:solidFill><a:srgbClr val="${colorHex(cell.color ?? 0xFF1F2937)}"/></a:solidFill>'
              '<a:latin typeface="微软雅黑"/><a:ea typeface="微软雅黑"/></a:rPr>'
              '<a:t>${esc(cell.text)}</a:t></a:r>');
        }
        buffer.write('</a:p></a:txBody><a:tcPr anchor="ctr">');
        if (cell.fill != null) {
          buffer.write('<a:solidFill><a:srgbClr val="${colorHex(cell.fill)}"/></a:solidFill>');
        }
        buffer.write('</a:tcPr></a:tc>');
      }
      buffer.write('</a:tr>');
    }
    buffer.write('</a:tbl></a:graphicData></a:graphic></p:graphicFrame>');
    return buffer.toString();
  }

  String _slideXml(Slide slide, Presentation presentation, List<String> imageRelIds) {
    final buffer = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<p:sld xmlns:a="$_aNs" xmlns:r="$_rNs2" xmlns:p="$_pNs"><p:cSld>')
      ..write('<p:bg><p:bgPr><a:solidFill><a:srgbClr val="${colorHex(slide.background)}"/></a:solidFill>'
          '<a:effectLst/></p:bgPr></p:bg>');
    buffer.write('<p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
        '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/>'
        '<a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>');
    var id = 2;
    for (var i = 0; i < slide.images.length && i < imageRelIds.length; i++) {
      buffer.write(_pictureXml(slide.images[i], imageRelIds[i], id++));
    }
    for (final table in slide.tables) {
      buffer.write(_tableXml(table, id++));
    }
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
