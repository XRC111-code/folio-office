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
    final inherit = pkg == null
        ? _Inherit()
        : _buildInherit(pkg, slideDir, relTargets, theme);

    // Slide background (p:cSld/p:bg/p:bgPr or p:bgRef), falling back to the
    // layout / master background.
    final cSld = _child(doc.rootElement, 'cSld');
    final bg = cSld == null ? null : _child(cSld, 'bg');
    int? bgColor;
    if (bg != null) {
      final bgPr = _child(bg, 'bgPr');
      final bgRef = _child(bg, 'bgRef');
      if (bgPr != null) {
        final sf = _child(bgPr, 'solidFill');
        if (sf != null) bgColor = _resolveColor(sf, theme);
        final gf = _child(bgPr, 'gradFill');
        if (gf != null) {
          final g = _parseGradient(gf, theme);
          if (g != null) {
            slide.backgroundColors = g['colors'] as List<int>;
            slide.backgroundStops = g['stops'] as List<double>;
            slide.backgroundAngle = g['angle'] as double;
            slide.background = slide.backgroundColors!.first;
          }
        }
      } else if (bgRef != null) {
        bgColor = _resolveColor(bgRef, theme);
      }
    }
    if (bgColor != null) slide.background = bgColor;
    else if (inherit.background != null) slide.background = inherit.background!;

    final spTree = _first(doc.rootElement, 'spTree');
    final container = spTree ?? doc.rootElement;
    var shapeIndex = 0;

    // Flatten group shapes (p:grpSp) into slide coordinates.
    final flat = <_FlatEl>[];
    void collect(XmlElement el, List<double> t) {
      final name = el.name.local;
      if (name == 'grpSp') {
        var nt = t;
        final grpPr = _child(el, 'grpSpPr');
        final xfrm = grpPr == null ? null : _child(grpPr, 'xfrm');
        if (xfrm != null) {
          final off = _child(xfrm, 'off');
          final ext = _child(xfrm, 'ext');
          final chOff = _child(xfrm, 'chOff');
          final chExt = _child(xfrm, 'chExt');
          double d(XmlElement? e, String a, double fallback) =>
              e == null ? fallback : (double.tryParse(_attr(e, a) ?? '') ?? fallback);
          final gx = d(off, 'x', 0), gy = d(off, 'y', 0);
          final gcx = d(ext, 'cx', 1), gcy = d(ext, 'cy', 1);
          final cx0 = d(chOff, 'x', 0), cy0 = d(chOff, 'y', 0);
          final ccx = d(chExt, 'cx', gcx == 0 ? 1 : gcx);
          final ccy = d(chExt, 'cy', gcy == 0 ? 1 : gcy);
          final rx = ccx == 0 ? 1 : gcx / ccx;
          final ry = ccy == 0 ? 1 : gcy / ccy;
          nt = [
            t[0] + t[2] * (gx - cx0 * rx),
            t[1] + t[3] * (gy - cy0 * ry),
            t[2] * rx,
            t[3] * ry,
          ];
        }
        for (final child in el.children.whereType<XmlElement>()) {
          collect(child, nt);
        }
        return;
      }
      if (name == 'sp' || name == 'pic' || name == 'graphicFrame') {
        flat.add(_FlatEl(el, t));
      }
    }
    for (final child in container.children.whereType<XmlElement>()) {
      collect(child, const [0.0, 0.0, 1.0, 1.0]);
    }

    for (final entry in flat) {
      final sp = entry.element;
      final tr = entry.transform;
      final isGrouped = tr[0] != 0 || tr[1] != 0 || tr[2] != 1 || tr[3] != 1;
      if (sp.name.local == 'pic') {
        _readPicture(slide, sp, pkg, slideDir, relTargets, transform: tr);
        continue;
      }
      if (sp.name.local == 'graphicFrame') {
        _readGraphicFrame(slide, sp, theme,
            transform: tr, pkg: pkg, slideDir: slideDir, relTargets: relTargets);
        continue;
      }
      if (sp.name.local != 'sp') continue;
      shapeIndex++;
      final spPr = _child(sp, 'spPr');
      final xfrm = spPr == null ? null : _child(spPr, 'xfrm');
      final off = xfrm == null ? null : _child(xfrm, 'off');
      final ext = xfrm == null ? null : _child(xfrm, 'ext');

      final nvSpPr = _child(sp, 'nvSpPr');
      final nvPr = nvSpPr == null ? null : _child(nvSpPr, 'nvPr');
      final ph = nvPr == null ? null : _child(nvPr, 'ph');
      final phType = ph == null ? 'body' : (_attr(ph, 'type') ?? 'body');
      if (phType == 'dt' || phType == 'ftr' || phType == 'sldNum') continue;

      final phIdx = ph == null ? null : int.tryParse(_attr(ph, 'idx') ?? '');
      final template = ph == null
          ? null
          : inherit.lookup(phType, phIdx);

      final slideW = Units.pxToEmu(presentation.width);
      final slideH = Units.pxToEmu(presentation.height);
      var x = off == null ? 0.0 : (double.tryParse(_attr(off, 'x') ?? '0') ?? 0);
      var y = off == null ? 0.0 : (double.tryParse(_attr(off, 'y') ?? '0') ?? 0);
      var cx = ext == null ? 0.0 : (double.tryParse(_attr(ext, 'cx') ?? '0') ?? 0);
      var cy = ext == null ? 0.0 : (double.tryParse(_attr(ext, 'cy') ?? '0') ?? 0);
      if (template != null) {
        if (xfrm == null || cx <= 0 || cy <= 0) {
          if (template.x != null && template.y != null && template.w != null && template.h != null) {
            x = template.x!;
            y = template.y!;
            cx = template.w!;
            cy = template.h!;
          }
        }
      }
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

      if (isGrouped) {
        x = tr[0] + tr[2] * x;
        y = tr[1] + tr[3] * y;
        cx = cx * tr[2];
        cy = cy * tr[3];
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
      List<int>? gradColors;
      List<double>? gradStops;
      double gradAngle = 0;
      int? shadowColor;
      double shadowBlur = 0;
      double shadowDx = 0;
      double shadowDy = 0;
      if (spPr != null) {
        for (final child in spPr.children.whereType<XmlElement>()) {
          if (child.name.local == 'solidFill') {
            final color = _resolveColor(child, theme);
            if (color != null) fill = color;
          } else if (child.name.local == 'gradFill') {
            final g = _parseGradient(child, theme);
            if (g != null) {
              gradColors = g['colors'] as List<int>;
              gradStops = g['stops'] as List<double>;
              gradAngle = g['angle'] as double;
              fill ??= gradColors.first;
            }
          } else if (child.name.local == 'ln') {
            final sf = _child(child, 'solidFill');
            if (sf != null) lineColor = _resolveColor(sf, theme);
          } else if (child.name.local == 'effectLst') {
            final shdw = _child(child, 'outerShdw');
            if (shdw != null) {
              shadowBlur = Units.emuToPx(double.tryParse(_attr(shdw, 'blurRad') ?? '0') ?? 0);
              final dist = Units.emuToPx(double.tryParse(_attr(shdw, 'dist') ?? '0') ?? 0);
              final dir = (double.tryParse(_attr(shdw, 'dir') ?? '0') ?? 0) / 60000 * math.pi / 180;
              shadowDx = dist * math.cos(dir);
              shadowDy = dist * math.sin(dir);
              shadowColor = _resolveColor(shdw, theme) ?? 0x66000000;
            }
          }
        }
      }
      double rotation = 0;
      if (xfrm != null) {
        final rot = double.tryParse(_attr(xfrm, 'rot') ?? '');
        if (rot != null) rotation = rot / 60000;
      }
      // Shapes that only reference a theme fill (p:style/a:fillRef).
      if (fill == null) {
        final styleEl = _child(sp, 'style');
        final fillRef = styleEl == null ? null : _child(styleEl, 'fillRef');
        if (fillRef != null && (_attr(fillRef, 'idx') ?? '0') != '0') {
          fill = _resolveColor(fillRef, theme);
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

      // Text body with rich paragraphs, inheriting placeholder/master styles.
      String text = '';
      double fontSize = phType == 'title' || phType == 'ctrTitle'
          ? 36
          : (phType == 'subTitle' ? 22 : 20);
      bool bold = false;
      bool italic = false;
      bool underline = false;
      int color = 0xFF202124;
      int align = 0;
      int anchor = template?.anchor ?? 1;
      bool bullet = false;
      String? fontFamily;
      List<SlideTextParagraph>? paragraphs;

      final txBody = _child(sp, 'txBody');
      if (txBody != null) {
        final bodyPr = _child(txBody, 'bodyPr');
        if (bodyPr != null) {
          final a = _attr(bodyPr, 'anchor');
          if (a == 't') anchor = 1;
          if (a == 'b') anchor = 2;
          if (a == 'ctr') anchor = 0;
        }
        final isPlaceholder = ph != null;
        final isTitle = isPlaceholder && (phType == 'title' || phType == 'ctrTitle');
        final isBody = isPlaceholder &&
            (phType == 'body' || phType == 'subTitle' || phType == 'obj');
        final masterLevels = isTitle
            ? inherit.titleLevels
            : (isBody
                ? inherit.bodyLevels
                : (isPlaceholder ? inherit.otherLevels : const <int, _LevelStyle>{}));
        final slideListStyle = _parseListStyle(_child(txBody, 'lstStyle'), theme);

        final built = <SlideTextParagraph>[];
        var firstRunSeen = false;
        for (final p in txBody.children.whereType<XmlElement>()) {
          if (p.name.local != 'p') continue;
          final pPr = _child(p, 'pPr');
          final level = pPr == null
              ? 0
              : (int.tryParse(_attr(pPr, 'lvl') ?? '0') ?? 0).clamp(0, 8);
          final ls = _LevelStyle();
          ls.mergeFrom(masterLevels[level]);
          ls.mergeFrom(template?.levels[level]);
          ls.mergeFrom(slideListStyle[level]);

          int paraAlign = ls.align ?? 0;
          if (pPr != null) {
            final al = _attr(pPr, 'algn');
            if (al == 'l') paraAlign = 0;
            if (al == 'ctr') paraAlign = 1;
            if (al == 'r') paraAlign = 2;
            if (al == 'just') paraAlign = 3;
          }

          bool paraBullet = ls.bullet ?? false;
          String paraBulletChar = ls.bulletChar ?? '•';
          if (pPr != null) {
            if (_child(pPr, 'buNone') != null) paraBullet = false;
            final buChar = _child(pPr, 'buChar');
            if (buChar != null) {
              paraBullet = true;
              paraBulletChar = _attr(buChar, 'char') ?? '•';
            }
            if (_child(pPr, 'buAutoNum') != null) paraBullet = true;
          }

          double? lineSpacing = ls.lineSpacing;
          double? spaceBeforePts;
          double? spaceAfterPts;
          double? spaceBeforePct;
          double? spaceAfterPct;
          if (pPr != null) {
            final spcBef = _child(pPr, 'spcBef');
            final spcAft = _child(pPr, 'spcAft');
            final lnSpc = _child(pPr, 'lnSpc');
            if (spcBef != null) {
              final pts = _child(spcBef, 'spcPts');
              final pct = _child(spcBef, 'spcPct');
              if (pts != null) spaceBeforePts = (double.tryParse(_attr(pts, 'val') ?? '') ?? 0) / 100;
              if (pct != null) spaceBeforePct = (double.tryParse(_attr(pct, 'val') ?? '') ?? 0) / 100000;
            }
            if (spcAft != null) {
              final pts = _child(spcAft, 'spcPts');
              final pct = _child(spcAft, 'spcPct');
              if (pts != null) spaceAfterPts = (double.tryParse(_attr(pts, 'val') ?? '') ?? 0) / 100;
              if (pct != null) spaceAfterPct = (double.tryParse(_attr(pct, 'val') ?? '') ?? 0) / 100000;
            }
            if (lnSpc != null) {
              final pct = _child(lnSpc, 'spcPct');
              if (pct != null) {
                lineSpacing = (double.tryParse(_attr(pct, 'val') ?? '') ?? 100000) / 100000;
              }
            }
          }
          if (spaceBeforePts == null && spaceBeforePct == null) {
            spaceBeforePts = ls.spaceBeforePt;
            spaceBeforePct = ls.spaceBeforePct;
          }
          if (spaceAfterPts == null && spaceAfterPct == null) {
            spaceAfterPts = ls.spaceAfterPt;
            spaceAfterPct = ls.spaceAfterPct;
          }

          final runs = <SlideTextRun>[];
          void addRun(XmlElement rEl, {bool isField = false}) {
            final rPr = _child(rEl, 'rPr');
            double? sz;
            bool? bFlag;
            bool? iFlag;
            bool? uFlag;
            int? rColor;
            String? rFont;
            if (rPr != null) {
              final szv = _attr(rPr, 'sz');
              if (szv != null) sz = double.tryParse(szv);
              final bv = _attr(rPr, 'b');
              if (bv != null) bFlag = bv == '1' || bv.toLowerCase() == 'true';
              final iv = _attr(rPr, 'i');
              if (iv != null) iFlag = iv == '1' || iv.toLowerCase() == 'true';
              final uv = _attr(rPr, 'u');
              if (uv != null) uFlag = uv != 'none';
              final sf = _child(rPr, 'solidFill');
              if (sf != null) rColor = _resolveColor(sf, theme);
              final latin = _child(rPr, 'latin');
              final ea = _child(rPr, 'ea');
              final face = (ea == null ? null : _attr(ea, 'typeface')) ??
                  (latin == null ? null : _attr(latin, 'typeface'));
              if (face != null && !face.startsWith('+')) rFont = face;
            }
            final buffer = StringBuffer();
            for (final t in rEl.children.whereType<XmlElement>()) {
              if (t.name.local == 't') buffer.write(t.innerText);
              if (t.name.local == 'br') buffer.write('\n');
            }
            final runSize = (sz == null ? null : sz / 100) ??
                ls.fontSize ??
                (phType == 'title' || phType == 'ctrTitle' ? 36 : (phType == 'subTitle' ? 22 : 20));
            final run = SlideTextRun(
              text: buffer.toString(),
              fontSize: runSize,
              bold: bFlag ?? ls.bold ?? false,
              italic: iFlag ?? false,
              underline: uFlag ?? false,
              color: rColor ?? ls.color ?? 0xFF202124,
              fontFamily: rFont ?? ls.fontFamily,
            );
            runs.add(run);
            if (!firstRunSeen) {
              firstRunSeen = true;
              fontSize = run.fontSize;
              bold = run.bold;
              italic = run.italic;
              underline = run.underline;
              color = run.color;
              fontFamily = run.fontFamily;
            }
          }

          for (final child in p.children.whereType<XmlElement>()) {
            if (child.name.local == 'r') {
              addRun(child);
            } else if (child.name.local == 'fld') {
              addRun(child, isField: true);
            } else if (child.name.local == 'br') {
              runs.add(SlideTextRun(
                text: '\n',
                fontSize: ls.fontSize ?? fontSize,
                bold: ls.bold ?? false,
                color: ls.color ?? color,
              ));
            }
          }

          final baseFont = runs.isNotEmpty ? runs.first.fontSize : (ls.fontSize ?? fontSize);
          final sb = spaceBeforePts ?? ((spaceBeforePct ?? 0) * baseFont);
          final sa = spaceAfterPts ?? ((spaceAfterPct ?? 0) * baseFont);
          built.add(SlideTextParagraph(
            runs: runs,
            align: paraAlign,
            level: level,
            bullet: paraBullet,
            bulletChar: paraBulletChar,
            indent: ls.indent ?? 0,
            spaceBefore: sb,
            spaceAfter: sa,
            lineSpacing: lineSpacing ?? 1.0,
          ));
        }

        if (built.isNotEmpty) {
          paragraphs = built;
          text = built.map((e) => e.text).join('\n');
          final firstPara = built.first;
          align = firstPara.align;
          bullet = firstPara.bullet;
        }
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
        paragraphs: paragraphs,
        gradientColors: gradColors,
        gradientStops: gradStops,
        gradientAngle: gradAngle,
        shadowColor: shadowColor,
        shadowBlur: shadowBlur,
        shadowDx: shadowDx,
        shadowDy: shadowDy,
        rotation: rotation,
      ));
    }
    if (slide.shapes.isEmpty) slide.layout = SlideLayout.blank;
    return slide;
  }

  _Inherit _buildInherit(
    OoxmlPackage pkg,
    String slideDir,
    Map<String, String> slideRels,
    Map<String, int> theme,
  ) {
    final inh = _Inherit();
    String? layoutPath;
    for (final target in slideRels.values) {
      if (target.contains('slideLayout')) {
        layoutPath = _resolvePartPath(slideDir, target);
        break;
      }
    }
    XmlDocument? layoutDoc;
    XmlDocument? masterDoc;
    if (layoutPath != null) {
      layoutDoc = pkg.readXml(layoutPath);
      final dir = layoutPath.contains('/') ? layoutPath.substring(0, layoutPath.lastIndexOf('/')) : '';
      final base = layoutPath.substring(layoutPath.lastIndexOf('/') + 1);
      final relPath = dir.isEmpty ? '_rels/$base.rels' : '$dir/_rels/$base.rels';
      final relDoc = pkg.readXml(relPath);
      if (relDoc != null) {
        for (final rel in relDoc.rootElement.children.whereType<XmlElement>()) {
          if (rel.name.local != 'Relationship') continue;
          final type = rel.getAttribute('Type') ?? '';
          final target = rel.getAttribute('Target');
          if (target != null && type.contains('slideMaster')) {
            masterDoc = pkg.readXml(_resolvePartPath(dir, target));
          }
        }
      }
    }
    if (masterDoc != null) {
      inh.background = _bgColorOf(masterDoc, theme);
      _parseTxStyles(masterDoc, inh, theme);
      _collectPlaceholders(masterDoc, inh, theme);
    }
    if (layoutDoc != null) {
      final lbg = _bgColorOf(layoutDoc, theme);
      if (lbg != null) inh.background = lbg;
      _collectPlaceholders(layoutDoc, inh, theme);
    }
    return inh;
  }

  int? _bgColorOf(XmlDocument doc, Map<String, int> theme) {
    final cSld = _child(doc.rootElement, 'cSld');
    final bg = cSld == null ? null : _child(cSld, 'bg');
    if (bg == null) return null;
    final bgPr = _child(bg, 'bgPr');
    if (bgPr != null) {
      final sf = _child(bgPr, 'solidFill');
      if (sf != null) return _resolveColor(sf, theme);
    }
    final bgRef = _child(bg, 'bgRef');
    if (bgRef != null) return _resolveColor(bgRef, theme);
    return null;
  }

  void _parseTxStyles(XmlDocument master, _Inherit inh, Map<String, int> theme) {
    final txStyles = _first(master.rootElement, 'txStyles');
    if (txStyles == null) return;
    for (final group in txStyles.children.whereType<XmlElement>()) {
      Map<int, _LevelStyle>? target;
      if (group.name.local == 'titleStyle') target = inh.titleLevels;
      if (group.name.local == 'bodyStyle') target = inh.bodyLevels;
      if (group.name.local == 'otherStyle') target = inh.otherLevels;
      if (target == null) continue;
      for (final lvl in group.children.whereType<XmlElement>()) {
        final m = RegExp(r'^lvl(\d+)pPr$').firstMatch(lvl.name.local);
        if (m == null) continue;
        final level = (int.parse(m.group(1)!) - 1).clamp(0, 8);
        target[level] = _parseLevelStyle(lvl, theme);
      }
    }
  }

  void _collectPlaceholders(XmlDocument doc, _Inherit inh, Map<String, int> theme) {
    final spTree = _first(doc.rootElement, 'spTree');
    if (spTree == null) return;
    for (final sp in spTree.children.whereType<XmlElement>()) {
      if (sp.name.local != 'sp') continue;
      final nvSpPr = _child(sp, 'nvSpPr');
      final nvPr = nvSpPr == null ? null : _child(nvSpPr, 'nvPr');
      final ph = nvPr == null ? null : _child(nvPr, 'ph');
      if (ph == null) continue;
      final type = _attr(ph, 'type');
      final idx = _attr(ph, 'idx');
      final tpl = _PhTemplate();
      final spPr = _child(sp, 'spPr');
      final xfrm = spPr == null ? null : _child(spPr, 'xfrm');
      if (xfrm != null) {
        final off = _child(xfrm, 'off');
        final ext = _child(xfrm, 'ext');
        if (off != null && ext != null) {
          tpl.x = double.tryParse(_attr(off, 'x') ?? '');
          tpl.y = double.tryParse(_attr(off, 'y') ?? '');
          tpl.w = double.tryParse(_attr(ext, 'cx') ?? '');
          tpl.h = double.tryParse(_attr(ext, 'cy') ?? '');
        }
      }
      final txBody = _child(sp, 'txBody');
      if (txBody != null) {
        final bodyPr = _child(txBody, 'bodyPr');
        if (bodyPr != null) {
          final a = _attr(bodyPr, 'anchor');
          if (a == 't') tpl.anchor = 1;
          if (a == 'b') tpl.anchor = 2;
          if (a == 'ctr') tpl.anchor = 0;
        }
        final levels = _parseListStyle(_child(txBody, 'lstStyle'), theme);
        tpl.levels.addAll(levels);
      }
      if (type != null) {
        (inh.templates['t:$type'] ??= _PhTemplate()).mergeFrom(tpl);
      }
      if (idx != null) {
        (inh.templates['i:$idx'] ??= _PhTemplate()).mergeFrom(tpl);
      }
    }
  }

  Map<int, _LevelStyle> _parseListStyle(XmlElement? lstStyle, Map<String, int> theme) {
    final result = <int, _LevelStyle>{};
    if (lstStyle == null) return result;
    for (final lvl in lstStyle.children.whereType<XmlElement>()) {
      final m = RegExp(r'^lvl(\d+)pPr$').firstMatch(lvl.name.local);
      if (m == null) continue;
      final level = (int.parse(m.group(1)!) - 1).clamp(0, 8);
      result[level] = _parseLevelStyle(lvl, theme);
    }
    return result;
  }

  _LevelStyle _parseLevelStyle(XmlElement lvlPPr, Map<String, int> theme) {
    final ls = _LevelStyle();
    final al = _attr(lvlPPr, 'algn');
    if (al == 'l') ls.align = 0;
    if (al == 'ctr') ls.align = 1;
    if (al == 'r') ls.align = 2;
    if (al == 'just') ls.align = 3;
    final marL = double.tryParse(_attr(lvlPPr, 'marL') ?? '');
    if (marL != null) ls.indent = Units.emuToPx(marL);
    final marLAttr = double.tryParse(_attr(lvlPPr, 'indent') ?? '');
    if (marLAttr != null) ls.hanging = Units.emuToPx(marLAttr);
    if (_child(lvlPPr, 'buNone') != null) {
      ls.bullet = false;
    }
    final buChar = _child(lvlPPr, 'buChar');
    if (buChar != null) {
      ls.bullet = true;
      ls.bulletChar = _attr(buChar, 'char') ?? '•';
    }
    if (_child(lvlPPr, 'buAutoNum') != null) {
      ls.bullet = true;
      ls.bulletChar = '•';
    }
    final spcBef = _child(lvlPPr, 'spcBef');
    final spcAft = _child(lvlPPr, 'spcAft');
    final lnSpc = _child(lvlPPr, 'lnSpc');
    if (spcBef != null) {
      final pts = _child(spcBef, 'spcPts');
      final pct = _child(spcBef, 'spcPct');
      if (pts != null) ls.spaceBeforePt = (double.tryParse(_attr(pts, 'val') ?? '') ?? 0) / 100;
      if (pct != null) ls.spaceBeforePct = (double.tryParse(_attr(pct, 'val') ?? '') ?? 0) / 100000;
    }
    if (spcAft != null) {
      final pts = _child(spcAft, 'spcPts');
      final pct = _child(spcAft, 'spcPct');
      if (pts != null) ls.spaceAfterPt = (double.tryParse(_attr(pts, 'val') ?? '') ?? 0) / 100;
      if (pct != null) ls.spaceAfterPct = (double.tryParse(_attr(pct, 'val') ?? '') ?? 0) / 100000;
    }
    if (lnSpc != null) {
      final pct = _child(lnSpc, 'spcPct');
      if (pct != null) {
        ls.lineSpacing = (double.tryParse(_attr(pct, 'val') ?? '') ?? 100000) / 100000;
      }
    }
    final defRPr = _child(lvlPPr, 'defRPr');
    if (defRPr != null) {
      final sz = double.tryParse(_attr(defRPr, 'sz') ?? '');
      if (sz != null) ls.fontSize = sz / 100;
      final bv = _attr(defRPr, 'b');
      if (bv != null) ls.bold = bv == '1' || bv.toLowerCase() == 'true';
      final sf = _child(defRPr, 'solidFill');
      if (sf != null) ls.color = _resolveColor(sf, theme);
      final latin = _child(defRPr, 'latin');
      final ea = _child(defRPr, 'ea');
      final face = (ea == null ? null : _attr(ea, 'typeface')) ??
          (latin == null ? null : _attr(latin, 'typeface'));
      if (face != null && !face.startsWith('+')) ls.fontFamily = face;
    }
    return ls;
  }

  static Map<String, dynamic>? _parseGradient(XmlElement gradFill, Map<String, int> theme) {
    final gsLst = _child(gradFill, 'gsLst');
    if (gsLst == null) return null;
    final colors = <int>[];
    final stops = <double>[];
    for (final gs in gsLst.children.whereType<XmlElement>()) {
      if (gs.name.local != 'gs') continue;
      final pos = (double.tryParse(_attr(gs, 'pos') ?? '0') ?? 0) / 100000;
      final color = _resolveColor(gs, theme);
      if (color == null) continue;
      colors.add(color);
      stops.add(pos.clamp(0.0, 1.0));
    }
    if (colors.isEmpty) return null;
    if (colors.length == 1) {
      colors.add(colors.first);
      stops.add(1);
    }
    double angle = 0;
    final lin = _child(gradFill, 'lin');
    if (lin != null) {
      angle = (double.tryParse(_attr(lin, 'ang') ?? '0') ?? 0) / 60000;
    }
    return {'colors': colors, 'stops': stops, 'angle': angle};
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
      int? base;
      if (el.name.local == 'srgbClr') {
        final val = _attr(el, 'val');
        if (val != null && RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(val)) {
          base = 0xFF000000 | int.parse(val, radix: 16);
        }
      } else if (el.name.local == 'schemeClr') {
        final val = _attr(el, 'val');
        if (val != null) {
          base = theme[_schemeAlias(val)] ?? theme[val];
        }
      } else if (el.name.local == 'sysClr') {
        final val = _attr(el, 'lastClr') ?? _attr(el, 'val');
        if (val != null && RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(val)) {
          base = 0xFF000000 | int.parse(val, radix: 16);
        }
      }
      if (base == null) continue;
      // Apply common DrawingML color transforms (tint / shade / lumMod / lumOff).
      int c = base;
      for (final mod in el.children.whereType<XmlElement>()) {
        final v = double.tryParse(_attr(mod, 'val') ?? '');
        if (v == null) continue;
        final factor = v / 100000;
        if (mod.name.local == 'tint') {
          c = _mixColor(c, 0xFFFFFFFF, 1 - factor);
        } else if (mod.name.local == 'shade') {
          c = _mixColor(c, 0xFF000000, 1 - factor);
        } else if (mod.name.local == 'lumMod') {
          c = _adjustLum(c, factor, 0);
        } else if (mod.name.local == 'lumOff') {
          c = _adjustLum(c, 1, v / 100000);
        } else if (mod.name.local == 'alpha') {
          final a = ((v / 100000) * 255).round().clamp(0, 255);
          c = (c & 0x00FFFFFF) | (a << 24);
        }
      }
      return c;
    }
    return null;
  }

  static int _mixColor(int a, int b, double t) {
    t = t.clamp(0.0, 1.0);
    int ch(int shift) {
      final ca = (a >> shift) & 0xFF;
      final cb = (b >> shift) & 0xFF;
      return ((ca * (1 - t) + cb * t).round()).clamp(0, 255);
    }
    return 0xFF000000 | (ch(16) << 16) | (ch(8) << 8) | ch(0);
  }

  static int _adjustLum(int color, double mod, double off) {
    double r = ((color >> 16) & 0xFF) / 255;
    double g = ((color >> 8) & 0xFF) / 255;
    double b = (color & 0xFF) / 255;
    final maxC = math.max(r, math.max(g, b));
    final minC = math.min(r, math.min(g, b));
    double l = (maxC + minC) / 2;
    double h = 0, s = 0;
    if (maxC != minC) {
      final d = maxC - minC;
      s = l > 0.5 ? d / (2 - maxC - minC) : d / (maxC + minC);
      if (maxC == r) h = (g - b) / d + (g < b ? 6 : 0);
      else if (maxC == g) h = (b - r) / d + 2;
      else h = (r - g) / d + 4;
      h /= 6;
    }
    l = (l * mod + off).clamp(0.0, 1.0);
    double hue2rgb(double p, double q, double t) {
      if (t < 0) t += 1;
      if (t > 1) t -= 1;
      if (t < 1 / 6) return p + (q - p) * 6 * t;
      if (t < 1 / 2) return q;
      if (t < 2 / 3) return p + (q - p) * (2 / 3 - t) * 6;
      return p;
    }
    double rr, gg, bb;
    if (s == 0) {
      rr = gg = bb = l;
    } else {
      final q = l < 0.5 ? l * (1 + s) : l + s - l * s;
      final p = 2 * l - q;
      rr = hue2rgb(p, q, h + 1 / 3);
      gg = hue2rgb(p, q, h);
      bb = hue2rgb(p, q, h - 1 / 3);
    }
    return 0xFF000000 | ((rr * 255).round() << 16) | ((gg * 255).round() << 8) | (bb * 255).round();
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
    Map<String, String> relTargets, {
    List<double> transform = const [0.0, 0.0, 1.0, 1.0],
  }) {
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
    var px = Units.emuToPx(double.tryParse(_attr(off, 'x') ?? '0') ?? 0);
    var py = Units.emuToPx(double.tryParse(_attr(off, 'y') ?? '0') ?? 0);
    var pw = math.max(1.0, Units.emuToPx(double.tryParse(_attr(ext, 'cx') ?? '0') ?? 0));
    var ph = math.max(1.0, Units.emuToPx(double.tryParse(_attr(ext, 'cy') ?? '0') ?? 0));
    px = transform[0] + transform[2] * px;
    py = transform[1] + transform[3] * py;
    pw *= transform[2];
    ph *= transform[3];
    slide.images.add(SlideImage(
      id: 'img${slide.images.length + 1}',
      bytes: bytes,
      x: px,
      y: py,
      width: pw,
      height: ph,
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

  void _readGraphicFrame(
    Slide slide,
    XmlElement frame,
    Map<String, int> theme, {
    List<double> transform = const [0.0, 0.0, 1.0, 1.0],
    OoxmlPackage? pkg,
    String slideDir = 'ppt/slides',
    Map<String, String> relTargets = const {},
  }) {
    final chartEl = _first(frame, 'chart');
    if (chartEl != null) {
      _readChart(slide, frame, chartEl, theme, transform, pkg, slideDir, relTargets);
    }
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
    // Default/medium table styles: when the file relies on a table style rather
    // than explicit cell fills, apply a reasonable approximation (accent header,
    // banded rows, white text on the header).
    bool anyFill = false;
    for (final r in rows) {
      for (final c in r) {
        if (c.fill != null) anyFill = true;
      }
    }
    final tblPr = _child(tbl, 'tblPr');
    final hasStyle = tblPr != null && _child(tblPr, 'tableStyleId') != null;
    if (!anyFill && hasStyle) {
      final accent = theme['accent1'] ?? 0xFF4472C4;
      for (var r = 0; r < rows.length; r++) {
        for (final c in rows[r]) {
          if (r == 0) {
            c.fill = accent;
            c.color = 0xFFFFFFFF;
            c.bold = true;
          } else if (r.isOdd) {
            c.fill = _mixColor(accent, 0xFFFFFFFF, 0.78);
          } else {
            c.fill = _mixColor(accent, 0xFFFFFFFF, 0.90);
          }
        }
      }
    }
    final w = Units.emuToPx(double.tryParse(_attr(ext ?? frame, 'cx') ?? '0') ?? 0);
    var h = Units.emuToPx(double.tryParse(_attr(ext ?? frame, 'cy') ?? '0') ?? 0);
    if (h <= 0) h = totalHeight;
    var tx = Units.emuToPx(double.tryParse(_attr(off ?? frame, 'x') ?? '0') ?? 0);
    var ty = Units.emuToPx(double.tryParse(_attr(off ?? frame, 'y') ?? '0') ?? 0);
    tx = transform[0] + transform[2] * tx;
    ty = transform[1] + transform[3] * ty;
    final tw = math.max(1.0, w) * transform[2];
    final th = math.max(1.0, h) * transform[3];
    slide.tables.add(SlideTable(
      id: 'tbl${slide.tables.length + 1}',
      x: tx,
      y: ty,
      width: tw,
      height: th,
      columnWidths: [for (final cw in colWidths) cw * transform[2]],
      rows: rows,
    ));
  }

  void _readChart(
    Slide slide,
    XmlElement frame,
    XmlElement chartEl,
    Map<String, int> theme,
    List<double> transform,
    OoxmlPackage? pkg,
    String slideDir,
    Map<String, String> relTargets,
  ) {
    if (pkg == null) return;
    final rid = _attr(chartEl, 'id');
    if (rid == null) return;
    final target = relTargets[rid];
    if (target == null) return;
    final chartPath = _resolvePartPath(slideDir, target);
    final xml = pkg.readXml(chartPath);
    if (xml == null) return;
    final root = xml.rootElement;
    final plotArea = _first(root, 'plotArea');
    if (plotArea == null) return;

    XmlElement? plot;
    String type = 'column';
    for (final child in plotArea.children.whereType<XmlElement>()) {
      final n = child.name.local;
      if (n == 'barChart' || n == 'bar3DChart') {
        plot = child;
        final dirEl = _child(child, 'barDir');
        type = (_attr(dirEl ?? child, 'val') ?? 'col') == 'bar' ? 'bar' : 'column';
        break;
      }
      if (n == 'lineChart' || n == 'line3DChart') {
        plot = child;
        type = 'line';
        break;
      }
      if (n == 'pieChart' || n == 'pie3DChart' || n == 'doughnutChart' || n == 'ofPieChart') {
        plot = child;
        type = 'pie';
        break;
      }
      if (n == 'areaChart' || n == 'area3DChart') {
        plot = child;
        type = 'line';
        break;
      }
    }
    if (plot == null) return;

    // Categories (first series).
    final categories = <String>[];
    String? catPath;
    void readCache(XmlElement? container, List<String> out) {
      if (container == null) return;
      final strCache = _first(container, 'strCache');
      final numCache = _first(container, 'numCache');
      final cache = strCache ?? numCache;
      final pts = cache == null ? null : _first(cache, 'pt');
      if (cache == null) return;
      final items = <MapEntry<int, String>>[];
      for (final pt in cache.descendants.whereType<XmlElement>()) {
        if (pt.name.local != 'pt') continue;
        final idx = int.tryParse(_attr(pt, 'idx') ?? '') ?? 0;
        final v = _child(pt, 'v');
        if (v != null) items.add(MapEntry(idx, v.innerText));
      }
      items.sort((a, b) => a.key.compareTo(b.key));
      out.addAll(items.map((e) => e.value));
    }

    final series = <SlideChartSeries>[];
    final palette = <int>[
      theme['accent1'] ?? 0xFF4472C4,
      theme['accent2'] ?? 0xFFED7D31,
      theme['accent3'] ?? 0xFFA5A5A5,
      theme['accent4'] ?? 0xFFFFC000,
      theme['accent5'] ?? 0xFF5B9BD5,
      theme['accent6'] ?? 0xFF70AD47,
    ];
    var sIdx = 0;
    for (final ser in plot.children.whereType<XmlElement>()) {
      if (ser.name.local != 'ser') continue;
      final s = SlideChartSeries();
      final tx = _child(ser, 'tx');
      if (tx != null) {
        final v = _first(tx, 'v');
        if (v != null) s.name = v.innerText;
        if (s.name.isEmpty) {
          final strs = <String>[];
          readCache(tx, strs);
          if (strs.isNotEmpty) s.name = strs.first;
        }
      }
      final cat = _child(ser, 'cat') ?? _child(ser, 'xVal');
      if (cat != null && categories.isEmpty) {
        final container = _first(cat, 'strRef') ?? _first(cat, 'numRef') ?? cat;
        final catValues = <String>[];
        readCache(container, catValues);
        categories.addAll(catValues);
      }
      final val = _child(ser, 'val') ?? _child(ser, 'yVal');
      if (val != null) {
        final container = _first(val, 'numRef') ?? val;
        final numCache = _first(container, 'numCache');
        if (numCache != null) {
          final items = <MapEntry<int, double>>[];
          for (final pt in numCache.descendants.whereType<XmlElement>()) {
            if (pt.name.local != 'pt') continue;
            final idx = int.tryParse(_attr(pt, 'idx') ?? '') ?? 0;
            final v = _child(pt, 'v');
            final d = v == null ? null : double.tryParse(v.innerText);
            if (d != null) items.add(MapEntry(idx, d));
          }
          items.sort((a, b) => a.key.compareTo(b.key));
          s.values.addAll(items.map((e) => e.value));
        }
      }
      final spPr = _child(ser, 'spPr');
      if (spPr != null) {
        final sf = _child(spPr, 'solidFill');
        if (sf != null) s.color = _resolveColor(sf, theme);
        else {
          final ln = _child(spPr, 'ln');
          final lsf = ln == null ? null : _child(ln, 'solidFill');
          if (lsf != null) s.color = _resolveColor(lsf, theme);
        }
      }
      s.color ??= palette[sIdx % palette.length];
      sIdx++;
      series.add(s);
    }
    if (series.isEmpty) return;

    // Pie slice colors can be overridden per data point (c:dPt).
    Map<int, int>? pieColors;
    if (type == 'pie') {
      for (final ser in plot.children.whereType<XmlElement>()) {
        if (ser.name.local != 'ser') continue;
        final dPts = <int, int>{};
        for (final dPt in ser.children.whereType<XmlElement>()) {
          if (dPt.name.local != 'dPt') continue;
          final idx = int.tryParse(_attr(_child(dPt, 'idx') ?? dPt, 'val') ?? '') ?? 0;
          final spPr = _child(dPt, 'spPr');
          final sf = spPr == null ? null : _child(spPr, 'solidFill');
          final c = sf == null ? null : _resolveColor(sf, theme);
          if (c != null) dPts[idx] = c;
        }
        if (dPts.isNotEmpty) pieColors = dPts;
        break;
      }
      // Fill any slices without explicit colours from the theme accents.
      final accents = <int>[
        theme['accent1'] ?? 0xFF4472C4,
        theme['accent2'] ?? 0xFFED7D31,
        theme['accent3'] ?? 0xFFA5A5A5,
        theme['accent4'] ?? 0xFFFFC000,
        theme['accent5'] ?? 0xFF5B9BD5,
        theme['accent6'] ?? 0xFF70AD47,
      ];
      final sliceCount = series.first.values.length;
      pieColors ??= <int, int>{};
      for (var i = 0; i < sliceCount; i++) {
        pieColors.putIfAbsent(i, () => accents[i % accents.length]);
      }
    }

    // Chart title.
    String title = '';
    final titleEl = _child(_child(root, 'chart') ?? root, 'title');
    if (titleEl != null) {
      final texts = <String>[];
      for (final t in titleEl.descendants.whereType<XmlElement>()) {
        if (t.name.local == 't') texts.add(t.innerText);
      }
      title = texts.join();
    }
    final legendEl = _child(_child(root, 'chart') ?? root, 'legend');
    final xfrm = _first(frame, 'xfrm');
    final off = xfrm == null ? null : _child(xfrm, 'off');
    final ext = xfrm == null ? null : _child(xfrm, 'ext');
    var cx = Units.emuToPx(double.tryParse(_attr(off ?? frame, 'x') ?? '0') ?? 0);
    var cy = Units.emuToPx(double.tryParse(_attr(off ?? frame, 'y') ?? '0') ?? 0);
    var cw = Units.emuToPx(double.tryParse(_attr(ext ?? frame, 'cx') ?? '0') ?? 0);
    var ch = Units.emuToPx(double.tryParse(_attr(ext ?? frame, 'cy') ?? '0') ?? 0);
    cx = transform[0] + transform[2] * cx;
    cy = transform[1] + transform[3] * cy;
    cw *= transform[2];
    ch *= transform[3];

    final chart = SlideChart(
      id: 'chart${slide.charts.length + 1}',
      type: type,
      x: cx,
      y: cy,
      width: math.max(1, cw),
      height: math.max(1, ch),
      title: title,
      categories: categories,
      series: series,
      legend: legendEl != null,
      pieColors: pieColors,
    );
    slide.charts.add(chart);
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
    var chartIndex = 0;
    final mediaExts = <String, String>{};
    for (var i = 0; i < presentation.slides.length; i++) {
      final id = 'rId${i + 2}';
      slideRelIds.add(id);
      final slide = presentation.slides[i];
      final imageRelIds = <String>[];
      final chartRelIds = <String>[];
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
      for (final chart in slide.charts) {
        chartIndex++;
        final chartPart = 'ppt/charts/chart$chartIndex.xml';
        writer.addXmlPart(chartPart, _chartXml(chart),
            'application/vnd.openxmlformats-officedocument.drawingml.chart+xml');
        final rid = 'rId${slideRels.length + 1}';
        chartRelIds.add(rid);
        slideRels.add({
          'id': rid,
          'type': 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/chart',
          'target': '../charts/chart$chartIndex.xml',
        });
      }
      writer.addXmlPart(
        'ppt/slides/slide${i + 1}.xml',
        _slideXml(slide, presentation, imageRelIds, chartRelIds),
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

  String _chartFrameXml(SlideChart chart, String rid, int id) {
    return '<p:graphicFrame><p:nvGraphicFramePr>'
        '<p:cNvPr id="$id" name="Chart $id"/>'
        '<p:cNvGraphicFramePr/><p:nvPr/></p:nvGraphicFramePr>'
        '<p:xfrm><a:off x="${Units.pxToEmu(chart.x)}" y="${Units.pxToEmu(chart.y)}"/>'
        '<a:ext cx="${Units.pxToEmu(math.max(1, chart.width))}" cy="${Units.pxToEmu(math.max(1, chart.height))}"/>'
        '</p:xfrm><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/chart">'
        '<c:chart xmlns:c="http://schemas.openxmlformats.org/drawingml/2006/chart" r:id="$rid"/>'
        '</a:graphicData></a:graphic></p:graphicFrame>';
  }

  String _chartXml(SlideChart chart) {
    const cNs = 'http://schemas.openxmlformats.org/drawingml/2006/chart';
    final buffer = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<c:chartSpace xmlns:c="$cNs" xmlns:a="$_aNs" xmlns:r="$_rNs2">')
      ..write('<c:chart><c:autoTitleDeleted val="${chart.title.isEmpty ? 1 : 0}"/>');
    if (chart.title.isNotEmpty) {
      buffer.write('<c:title><c:tx><c:rich><a:bodyPr/><a:lstStyle/><a:p><a:pPr algn="ctr"/>'
          '<a:r><a:rPr lang="zh-CN" sz="1400" b="1"/><a:t>${esc(chart.title)}</a:t></a:r>'
          '</a:p></c:rich></c:tx><c:overlay val="0"/></c:title>');
    }
    buffer.write('<c:plotArea><c:layout/>');

    String serXml(SlideChartSeries ser, int idx, bool pie) {
      final b = StringBuffer('<c:ser><c:idx val="$idx"/><c:order val="$idx"/>');
      b.write('<c:tx><c:strRef><c:f>Sheet1!\$B\$1</c:f><c:strCache><c:ptCount val="1"/>'
          '<c:pt idx="0"><c:v>${esc(ser.name.isEmpty ? '系列${idx + 1}' : ser.name)}</c:v></c:pt>'
          '</c:strCache></c:strRef></c:tx>');
      if (ser.color != null) {
        b.write('<c:spPr><a:solidFill><a:srgbClr val="${colorHex(ser.color)}"/></a:solidFill></c:spPr>');
      }
      if (pie && chart.pieColors != null) {
        final keys = chart.pieColors!.keys.toList()..sort();
        for (final i in keys) {
          b.write('<c:dPt><c:idx val="$i"/><c:spPr><a:solidFill>'
              '<a:srgbClr val="${colorHex(chart.pieColors![i])}"/></a:solidFill></c:spPr></c:dPt>');
        }
      }
      b.write('<c:cat><c:strRef><c:f>Sheet1!\$A\$2:\$A\$${chart.categories.length + 1}</c:f>'
          '<c:strCache><c:ptCount val="${chart.categories.length}"/>');
      for (var i = 0; i < chart.categories.length; i++) {
        b.write('<c:pt idx="$i"><c:v>${esc(chart.categories[i])}</c:v></c:pt>');
      }
      b.write('</c:strCache></c:strRef></c:cat>');
      b.write('<c:val><c:numRef><c:f>Sheet1!\$B\$2:\$B\$${ser.values.length + 1}</c:f>'
          '<c:numCache><c:formatCode>General</c:formatCode><c:ptCount val="${ser.values.length}"/>');
      for (var i = 0; i < ser.values.length; i++) {
        b.write('<c:pt idx="$i"><c:v>${ser.values[i]}</c:v></c:pt>');
      }
      b.write('</c:numCache></c:numRef></c:val></c:ser>');
      return b.toString();
    }

    if (chart.type == 'pie') {
      buffer.write('<c:pieChart><c:varyColors val="1"/>');
      if (chart.series.isNotEmpty) buffer.write(serXml(chart.series.first, 0, true));
      buffer.write('<c:firstSliceAng val="0"/></c:pieChart>');
    } else if (chart.type == 'line') {
      buffer.write('<c:lineChart><c:grouping val="standard"/><c:varyColors val="0"/>');
      for (var i = 0; i < chart.series.length; i++) {
        buffer.write(serXml(chart.series[i], i, false));
      }
      buffer.write('<c:marker val="1"/><c:axId val="1001"/><c:axId val="1002"/></c:lineChart>');
    } else {
      final barDir = chart.type == 'bar' ? 'bar' : 'col';
      buffer.write('<c:barChart><c:barDir val="$barDir"/><c:grouping val="clustered"/><c:varyColors val="0"/>');
      for (var i = 0; i < chart.series.length; i++) {
        buffer.write(serXml(chart.series[i], i, false));
      }
      buffer.write('<c:gapWidth val="150"/><c:axId val="1001"/><c:axId val="1002"/></c:barChart>');
    }
    if (chart.type != 'pie') {
      buffer.write('<c:catAx><c:axId val="1001"/><c:scaling><c:orientation val="minMax"/></c:scaling>'
          '<c:delete val="0"/><c:axPos val="${chart.type == 'bar' ? 'l' : 'b'}"/>'
          '<c:crossAx val="1002"/></c:catAx>'
          '<c:valAx><c:axId val="1002"/><c:scaling><c:orientation val="minMax"/></c:scaling>'
          '<c:delete val="0"/><c:axPos val="${chart.type == 'bar' ? 'b' : 'l'}"/>'
          '<c:crossAx val="1001"/><c:crossBetween val="between"/></c:valAx>');
    }
    buffer.write('</c:plotArea>');
    if (chart.legend) {
      buffer.write('<c:legend><c:legendPos val="b"/><c:overlay val="0"/></c:legend>');
    }
    buffer.write('<c:plotVisOnly val="1"/></c:chart></c:chartSpace>');
    return buffer.toString();
  }

  String _gradientXml(List<int> colors, List<double>? stops, double angle) {
    final buffer = StringBuffer('<a:gradFill><a:gsLst>');
    for (var i = 0; i < colors.length; i++) {
      final pos = stops != null && i < stops.length
          ? (stops[i] * 100000).round().clamp(0, 100000)
          : ((i / (colors.length - 1)) * 100000).round();
      final alpha = ((colors[i] >> 24) & 0xFF) / 255;
      buffer.write('<a:gs pos="$pos"><a:srgbClr val="${colorHex(colors[i])}">');
      if (alpha < 0.999) buffer.write('<a:alpha val="${(alpha * 100000).round()}"/>');
      buffer.write('</a:srgbClr></a:gs>');
    }
    buffer.write('</a:gsLst><a:lin ang="${(angle * 60000).round()}" scaled="1"/></a:gradFill>');
    return buffer.toString();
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

  String _slideXml(Slide slide, Presentation presentation, List<String> imageRelIds,
      [List<String> chartRelIds = const <String>[]]) {
    final buffer = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<p:sld xmlns:a="$_aNs" xmlns:r="$_rNs2" xmlns:p="$_pNs"><p:cSld>')
      ..write('<p:bg><p:bgPr>');
    if (slide.backgroundColors != null && slide.backgroundColors!.length >= 2) {
      buffer.write(_gradientXml(slide.backgroundColors!, slide.backgroundStops, slide.backgroundAngle));
    } else {
      buffer.write('<a:solidFill><a:srgbClr val="${colorHex(slide.background)}"/></a:solidFill>');
    }
    buffer.write('<a:effectLst/></p:bgPr></p:bg>');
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
    for (var i = 0; i < slide.charts.length && i < chartRelIds.length; i++) {
      buffer.write(_chartFrameXml(slide.charts[i], chartRelIds[i], id++));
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
    buffer.write('<p:spPr><a:xfrm${shape.rotation != 0 ? ' rot="${(shape.rotation * 60000).round()}"' : ''}>'
        '<a:off x="${Units.pxToEmu(shape.x)}" y="${Units.pxToEmu(shape.y)}"/>'
        '<a:ext cx="${Units.pxToEmu(math.max(1, shape.width))}" cy="${Units.pxToEmu(math.max(1, shape.height))}"/>'
        '</a:xfrm><a:prstGeom prst="$prst"><a:avLst/></a:prstGeom>');
    if (shape.gradientColors != null && shape.gradientColors!.length >= 2) {
      buffer.write(_gradientXml(shape.gradientColors!, shape.gradientStops, shape.gradientAngle));
    } else if (shape.fill != null) {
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
    if (shape.shadowColor != null) {
      final dist = math.sqrt(shape.shadowDx * shape.shadowDx + shape.shadowDy * shape.shadowDy);
      var dirDeg = math.atan2(shape.shadowDy, shape.shadowDx) * 180 / math.pi;
      if (dirDeg < 0) dirDeg += 360;
      final alpha = ((shape.shadowColor! >> 24) & 0xFF) / 255;
      buffer.write('<a:effectLst><a:outerShdw blurRad="${Units.pxToEmu(shape.shadowBlur).round()}" '
          'dist="${Units.pxToEmu(dist).round()}" dir="${(dirDeg * 60000).round()}" rotWithShape="0">'
          '<a:srgbClr val="${colorHex(shape.shadowColor)}">'
          '<a:alpha val="${(alpha * 100000).round()}"/></a:srgbClr></a:outerShdw></a:effectLst>');
    }
    buffer.write('</p:spPr>');

    buffer.write('<p:txBody><a:bodyPr wrap="square"');
    if (shape.anchor == 1) buffer.write(' anchor="t"');
    if (shape.anchor == 2) buffer.write(' anchor="b"');
    buffer.write('/><a:lstStyle/>');

    void writeRun(String text, {double? size, bool? bold, bool? italic, bool? underline, int? color, String? font}) {
      buffer.write('<a:r><a:rPr lang="zh-CN" sz="${((size ?? shape.fontSize) * 100).round()}"');
      if (bold ?? shape.bold) buffer.write(' b="1"');
      if (italic ?? shape.italic) buffer.write(' i="1"');
      if (underline ?? shape.underline) buffer.write(' u="sng"');
      buffer.write('><a:solidFill><a:srgbClr val="${colorHex(color ?? shape.color)}"/></a:solidFill>');
      final face = font ?? shape.fontFamily;
      buffer.write('<a:latin typeface="${esc(face)}"/><a:ea typeface="${esc(face)}"/>');
      buffer.write('</a:rPr><a:t>${esc(text)}</a:t></a:r>');
    }

    final paragraphs = shape.paragraphs;
    if (paragraphs != null && paragraphs.isNotEmpty) {
      for (final p in paragraphs) {
        buffer.write('<a:p><a:pPr marL="${Units.pxToEmu(p.indent).round()}"');
        if (p.level > 0) buffer.write(' lvl="${p.level}"');
        if (p.align == 1) buffer.write(' algn="ctr"');
        if (p.align == 2) buffer.write(' algn="r"');
        if (p.align == 3) buffer.write(' algn="just"');
        buffer.write('>');
        if (p.bullet) {
          buffer.write('<a:buFont typeface="Arial"/><a:buChar char="${esc(p.bulletChar)}"/>');
        } else {
          buffer.write('<a:buNone/>');
        }
        buffer.write('<a:spcBef><a:spcPts val="${(p.spaceBefore * 100).round()}"/></a:spcBef>');
        buffer.write('<a:spcAft><a:spcPts val="${(p.spaceAfter * 100).round()}"/></a:spcAft>');
        if (p.lineSpacing > 0) {
          buffer.write('<a:lnSpc><a:spcPct val="${(p.lineSpacing * 100000).round()}"/></a:lnSpc>');
        }
        buffer.write('</a:pPr>');
        for (final r in p.runs) {
          if (r.text.contains('\n')) {
            final parts = r.text.split('\n');
            for (var i = 0; i < parts.length; i++) {
              if (i > 0) buffer.write('<a:br/>');
              if (parts[i].isNotEmpty) {
                writeRun(parts[i], size: r.fontSize, bold: r.bold, italic: r.italic,
                    underline: r.underline, color: r.color, font: r.fontFamily);
              }
            }
          } else if (r.text.isNotEmpty) {
            writeRun(r.text, size: r.fontSize, bold: r.bold, italic: r.italic,
                underline: r.underline, color: r.color, font: r.fontFamily);
          }
        }
        buffer.write('</a:p>');
      }
    } else {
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
          writeRun(line);
        } else {
          buffer.write('<a:endParaRPr lang="zh-CN" sz="${(shape.fontSize * 100).round()}"/>');
        }
        buffer.write('</a:p>');
      }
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


class _LevelStyle {
  double? fontSize;
  bool? bold;
  int? color;
  int? align;
  bool? bullet;
  String? bulletChar;
  double? indent;
  double? hanging;
  double? spaceBeforePt;
  double? spaceAfterPt;
  double? spaceBeforePct;
  double? spaceAfterPct;
  double? lineSpacing;
  String? fontFamily;

  void mergeFrom(_LevelStyle? other) {
    if (other == null) return;
    fontSize ??= other.fontSize;
    bold ??= other.bold;
    color ??= other.color;
    align ??= other.align;
    if (other.bullet != null) bullet = other.bullet;
    if (other.bulletChar != null) bulletChar = other.bulletChar;
    indent ??= other.indent;
    hanging ??= other.hanging;
    spaceBeforePt ??= other.spaceBeforePt;
    spaceAfterPt ??= other.spaceAfterPt;
    spaceBeforePct ??= other.spaceBeforePct;
    spaceAfterPct ??= other.spaceAfterPct;
    lineSpacing ??= other.lineSpacing;
    fontFamily ??= other.fontFamily;
  }
}

class _PhTemplate {
  double? x;
  double? y;
  double? w;
  double? h;
  int? anchor;
  bool bullet = false;
  Map<int, _LevelStyle> levels = <int, _LevelStyle>{};

  void mergeFrom(_PhTemplate other) {
    x ??= other.x;
    y ??= other.y;
    w ??= other.w;
    h ??= other.h;
    anchor ??= other.anchor;
    for (final entry in other.levels.entries) {
      final existing = levels[entry.key];
      if (existing == null) {
        levels[entry.key] = entry.value;
      } else {
        existing.mergeFrom(entry.value);
      }
    }
  }
}

class _Inherit {
  final Map<String, _PhTemplate> templates = <String, _PhTemplate>{};
  final Map<int, _LevelStyle> titleLevels = <int, _LevelStyle>{};
  final Map<int, _LevelStyle> bodyLevels = <int, _LevelStyle>{};
  final Map<int, _LevelStyle> otherLevels = <int, _LevelStyle>{};
  int? background;

  _PhTemplate? lookup(String type, int? idx) {
    final byType = templates['t:$type'];
    final byIdx = idx == null ? null : templates['i:$idx'];
    if (byType == null) return byIdx;
    if (byIdx == null) return byType;
    final merged = _PhTemplate();
    merged.mergeFrom(byIdx);
    merged.mergeFrom(byType);
    return merged;
  }
}


class _FlatEl {
  _FlatEl(this.element, this.transform);
  final XmlElement element;
  final List<double> transform;
}
