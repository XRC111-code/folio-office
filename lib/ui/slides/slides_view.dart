import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import '../../model/slide/presentation.dart';
import '../common/ui_kit.dart';
import 'slides_controller.dart';

class SlidesView extends StatefulWidget {
  const SlidesView({Key? key, required this.controller}) : super(key: key);

  final SlidesController controller;

  @override
  State<SlidesView> createState() => _SlidesViewState();
}

class _SlidesViewState extends State<SlidesView> {
  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final presentation = controller.presentation;
        return Container(
          color: Wps.canvas,
          child: Row(
            children: [
              if (MediaQuery.of(context).size.width >= 700)
                _ThumbnailRail(controller: controller),
              Expanded(
                child: Column(
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final scale = math.min(
                            (constraints.maxWidth - 64) / presentation.width,
                            (constraints.maxHeight - 56) / presentation.height,
                          ).clamp(0.08, 2.0);
                          return Center(
                            child: Container(
                              width: presentation.width * scale,
                              height: presentation.height * scale,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                boxShadow: [
                                  BoxShadow(color: Colors.black.withOpacity(0.16), blurRadius: 16, offset: const Offset(0, 4)),
                                ],
                              ),
                              child: SlideCanvas(
                                controller: controller,
                                slide: controller.slide,
                                scale: scale,
                                interactive: true,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    if (controller.showNotes) _NotesBar(controller: controller),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ThumbnailRail extends StatelessWidget {
  const _ThumbnailRail({required this.controller});

  final SlidesController controller;

  @override
  Widget build(BuildContext context) {
    final presentation = controller.presentation;
    return Container(
      width: 176,
      decoration: const BoxDecoration(
        color: Color(0xFFF7F8FA),
        border: Border(right: BorderSide(color: Wps.border)),
      ),
      child: Column(
        children: [
          Container(
            height: 30,
            padding: const EdgeInsets.only(left: 10, right: 4),
            child: Row(
              children: [
                Text('幻灯片', style: Wps.base(size: 11.5, color: Wps.textSecondary)),
                const Spacer(),
                InkWell(
                  onTap: () => controller.addSlide(SlideLayout.titleContent),
                  child: const SizedBox(
                    width: 24,
                    height: 24,
                    child: Icon(Icons.add, size: 15, color: Wps.textSecondary),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 4),
              itemCount: presentation.slides.length,
              itemBuilder: (context, index) {
                final slide = presentation.slides[index];
                final active = index == presentation.selectedIndex;
                return _Thumbnail(
                  index: index,
                  slide: slide,
                  presentation: presentation,
                  active: active,
                  onTap: () => controller.selectSlide(index),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({
    required this.index,
    required this.slide,
    required this.presentation,
    required this.active,
    required this.onTap,
  });

  final int index;
  final Slide slide;
  final Presentation presentation;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 18,
              child: Text('${index + 1}', style: Wps.base(size: 11, color: Wps.textTertiary)),
            ),
            Expanded(
              child: AspectRatio(
                aspectRatio: presentation.width / presentation.height,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: active ? Wps.primary : Wps.borderStrong, width: active ? 2 : 1),
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final scale = constraints.maxWidth / presentation.width;
                      return ClipRect(
                        child: SlideCanvas(
                          controller: null,
                          slide: slide,
                          scale: scale,
                          interactive: false,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Renders one slide. When [interactive] is true shapes can be selected, moved,
/// resized and their text edited in place.
class SlideCanvas extends StatelessWidget {
  const SlideCanvas({
    Key? key,
    required this.controller,
    required this.slide,
    required this.scale,
    required this.interactive,
  }) : super(key: key);

  final SlidesController? controller;
  final Slide slide;
  final double scale;
  final bool interactive;

  @override
  Widget build(BuildContext context) {
    final bg = slide.backgroundColors != null && slide.backgroundColors!.length >= 2
        ? BoxDecoration(
            gradient: _gradient(
              slide.backgroundColors!,
              slide.backgroundStops,
              slide.backgroundAngle,
            ),
          )
        : BoxDecoration(color: Color(slide.background));
    return Container(
      decoration: bg,
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          for (final image in slide.images)
            _SlidePicture(image: image, scale: scale),
          for (final table in slide.tables)
            _SlideTableItem(table: table, scale: scale),
          for (final chart in slide.charts)
            _SlideChartItem(chart: chart, scale: scale),
          for (final shape in slide.shapes)
            _ShapeItem(
              key: ValueKey<String>('${slide.id}-${shape.id}'),
              shape: shape,
              scale: scale,
              controller: controller,
              interactive: interactive,
              selected: controller?.selectedShapeId == shape.id,
              editing: controller?.editingShapeId == shape.id,
            ),
        ],
      ),
    );
  }
}

LinearGradient _gradient(List<int> colors, List<double>? stops, double angleDeg) {
  // DrawingML angle: 0 = left-to-right, clockwise.
  final rad = angleDeg * math.pi / 180;
  final dx = math.cos(rad), dy = math.sin(rad);
  final begin = Alignment(-dx, -dy);
  final end = Alignment(dx, dy);
  return LinearGradient(
    begin: begin,
    end: end,
    colors: [for (final c in colors) Color(c)],
    stops: stops != null && stops.length == colors.length ? stops : null,
  );
}

class _SlidePicture extends StatelessWidget {
  const _SlidePicture({required this.image, required this.scale});

  final SlideImage image;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: image.x * scale,
      top: image.y * scale,
      width: math.max(1, image.width * scale),
      height: math.max(1, image.height * scale),
      child: Image.memory(
        image.bytes,
        fit: BoxFit.fill,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      ),
    );
  }
}

class _SlideTableItem extends StatelessWidget {
  const _SlideTableItem({required this.table, required this.scale});

  final SlideTable table;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final cols = table.rows.fold<int>(1, (a, r) => math.max(a, r.length));
    final rawWidths = <double>[
      for (var c = 0; c < cols; c++)
        c < table.columnWidths.length && table.columnWidths[c] > 0 ? table.columnWidths[c] : 1,
    ];
    final total = rawWidths.fold<double>(0, (a, b) => a + b);
    final factor = total > 0 ? table.width / total : 1;
    return Positioned(
      left: table.x * scale,
      top: table.y * scale,
      width: math.max(1, table.width * scale),
      height: math.max(1, table.height * scale),
      child: Column(
        children: [
          for (var r = 0; r < table.rows.length; r++)
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var c = 0; c < cols; c++)
                    SizedBox(
                      width: rawWidths[c] * factor * scale,
                      child: _tableCell(
                        c < table.rows[r].length
                            ? table.rows[r][c]
                            : SlideTableCell(),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _tableCell(SlideTableCell cell) {
    final align = cell.align == 1
        ? TextAlign.center
        : cell.align == 2
            ? TextAlign.right
            : TextAlign.left;
    return Container(
      decoration: BoxDecoration(
        color: cell.fill == null ? null : Color(cell.fill!),
        border: Border.all(color: const Color(0xFFD0D7E3), width: 0.8 * scale),
      ),
      padding: EdgeInsets.symmetric(horizontal: 8 * scale, vertical: 3 * scale),
      alignment: Alignment.centerLeft,
      child: Text(
        cell.text,
        textAlign: align,
        maxLines: 1,
        overflow: TextOverflow.clip,
        style: TextStyle(
          fontSize: math.max(1, cell.fontSize * _ptToPx * scale),
          color: Color(cell.color ?? 0xFF1F2937),
          fontWeight: cell.bold ? FontWeight.w700 : FontWeight.w400,
          fontFamily: '微软雅黑',
          fontFamilyFallback: const ['Microsoft YaHei', 'PingFang SC', 'Noto Sans SC', 'Noto Sans CJK SC'],
        ),
      ),
    );
  }
}

class _SlideChartItem extends StatelessWidget {
  const _SlideChartItem({required this.chart, required this.scale});

  final SlideChart chart;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: chart.x * scale,
      top: chart.y * scale,
      width: math.max(1, chart.width * scale),
      height: math.max(1, chart.height * scale),
      child: CustomPaint(painter: _ChartPainter(chart: chart, scale: scale)),
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({required this.chart, required this.scale});

  final SlideChart chart;
  final double scale;

  static const _palette = <int>[
    0xFF4472C4,
    0xFFED7D31,
    0xFFA5A5A5,
    0xFFFFC000,
    0xFF5B9BD5,
    0xFF70AD47,
  ];

  TextPainter _tp(String text, double size, {Color color = const Color(0xFF404040), FontWeight weight = FontWeight.w400, double? maxWidth}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: size,
          color: color,
          fontWeight: weight,
          height: 1.1,
          fontFamily: '微软雅黑',
          fontFamilyFallback: const ['Microsoft YaHei', 'PingFang SC', 'Noto Sans SC', 'Noto Sans CJK SC'],
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth ?? double.infinity);
    return tp;
  }

  String _fmt(double v) {
    if ((v - v.roundToDouble()).abs() < 0.005) return v.round().toString();
    return v.toStringAsFixed(1);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final baseFont = 10.5 * _ptToPx * scale;
    final paint = Paint()..color = Colors.white;
    canvas.drawRect(Offset.zero & size, paint);

    var top = 6.0 * scale;
    if (chart.title.isNotEmpty) {
      final tp = _tp(chart.title, 13 * _ptToPx * scale,
          color: const Color(0xFF1F2937), weight: FontWeight.w600, maxWidth: w - 16 * scale);
      tp.paint(canvas, Offset((w - tp.width) / 2, top));
      top += tp.height + 4 * scale;
    }

    if (chart.type == 'pie') {
      _paintPie(canvas, size, top, baseFont);
      return;
    }

    // Legend for column / bar / line charts.
    if (chart.legend && chart.series.isNotEmpty) {
      var lx = 10 * scale;
      for (final s in chart.series) {
        final color = Color(s.color ?? _palette[chart.series.indexOf(s) % _palette.length]);
        canvas.drawRect(Rect.fromLTWH(lx, top + 2 * scale, 9 * scale, 9 * scale), Paint()..color = color);
        lx += 13 * scale;
        final label = s.name.isEmpty ? '系列' : s.name;
        final tp = _tp(label, baseFont, color: const Color(0xFF404040));
        tp.paint(canvas, Offset(lx, top));
        lx += tp.width + 14 * scale;
        if (lx > w - 20 * scale) break;
      }
      top += 14 * _ptToPx * scale;
    }

    double maxV = 0, minV = 0;
    for (final s in chart.series) {
      for (final v in s.values) {
        if (v > maxV) maxV = v;
        if (v < minV) minV = v;
      }
    }
    if (maxV == minV) maxV = minV + 1;
    final range = maxV - minV;
    maxV += range * 0.08;
    if (minV < 0) minV -= range * 0.08;

    final left = 34 * scale;
    final right = 10 * scale;
    final bottom = 22 * scale;
    final plot = Rect.fromLTRB(left, top, w - right, h - bottom);
    if (plot.width <= 4 || plot.height <= 4) return;

    // Gridlines + value labels.
    const ticks = 4;
    final gridPaint = Paint()..color = const Color(0xFFD9DEE5)..strokeWidth = math.max(0.5, 0.7 * scale);
    for (var i = 0; i <= ticks; i++) {
      final v = minV + (maxV - minV) * i / ticks;
      final y = plot.bottom - plot.height * i / ticks;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
      final tp = _tp(_fmt(v), baseFont * 0.9, color: const Color(0xFF666666));
      tp.paint(canvas, Offset(plot.left - tp.width - 4 * scale, y - tp.height / 2));
    }
    final axisPaint = Paint()..color = const Color(0xFF9AA3B2)..strokeWidth = math.max(0.6, 0.8 * scale);
    canvas.drawLine(plot.bottomLeft, plot.bottomRight, axisPaint);
    canvas.drawLine(plot.topLeft, plot.bottomLeft, axisPaint);

    final cats = chart.categories;
    final catCount = math.max(
      cats.length,
      chart.series.fold<int>(0, (m, s) => math.max(m, s.values.length)),
    );
    if (catCount == 0) return;

    double yFor(double v) => plot.bottom - (v - minV) / (maxV - minV) * plot.height;

    if (chart.type == 'bar') {
      // Horizontal bars: categories on the y axis.
      final groupH = plot.height / catCount;
      final barH = groupH * 0.7 / math.max(1, chart.series.length);
      final xFor = (double v) => plot.left + (v - minV) / (maxV - minV) * plot.width;
      for (var c = 0; c < catCount; c++) {
        final cy = plot.top + groupH * c;
        final label = c < cats.length ? cats[c] : '';
        final tp = _tp(label, baseFont * 0.9, color: const Color(0xFF404040), maxWidth: left - 4 * scale);
        tp.paint(canvas, Offset(plot.left - tp.width - 4 * scale, cy + groupH / 2 - tp.height / 2));
        for (var si = 0; si < chart.series.length; si++) {
          final s = chart.series[si];
          if (c >= s.values.length) continue;
          final v = s.values[c];
          final x0 = xFor(0);
          final x1 = xFor(v);
          final rect = Rect.fromLTRB(math.min(x0, x1), cy + groupH * 0.15 + barH * si,
              math.max(x0, x1), cy + groupH * 0.15 + barH * (si + 1));
          canvas.drawRect(rect, Paint()..color = Color(s.color ?? _palette[si % _palette.length]));
        }
      }
      return;
    }

    // Column chart / line chart share the vertical plot.
    final groupW = plot.width / catCount;
    final plotInnerLeft = chart.type == 'column' ? plot.left : plot.left;
    final groupWidth = (plot.right - plotInnerLeft) / catCount;
    final barW = groupWidth * 0.7 / math.max(1, chart.series.length);
    final zeroY = yFor(0.0 < minV ? minV : (0.0 > maxV ? maxV : 0.0));

    for (var c = 0; c < catCount; c++) {
      final label = c < cats.length ? cats[c] : '';
      if (label.isNotEmpty) {
        final tp = _tp(label, baseFont * 0.88, color: const Color(0xFF404040), maxWidth: groupWidth);
        tp.paint(canvas, Offset(plot.left + groupWidth * c + (groupWidth - tp.width) / 2, plot.bottom + 5 * scale));
      }
    }

    if (chart.type == 'column') {
      for (var si = 0; si < chart.series.length; si++) {
        final s = chart.series[si];
        final color = Color(s.color ?? _palette[si % _palette.length]);
        for (var c = 0; c < s.values.length && c < catCount; c++) {
          final v = s.values[c];
          final x = plot.left + groupWidth * c + groupWidth * 0.15 + barW * si;
          final y1 = yFor(v);
          final rect = Rect.fromLTRB(x, math.min(y1, zeroY), x + barW, math.max(y1, zeroY));
          canvas.drawRect(rect, Paint()..color = color);
        }
      }
    } else if (chart.type == 'line') {
      for (var si = 0; si < chart.series.length; si++) {
        final s = chart.series[si];
        final color = Color(s.color ?? _palette[si % _palette.length]);
        final line = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.0, 2.2 * scale)
          ..strokeJoin = StrokeJoin.round;
        final path = Path();
        var started = false;
        for (var c = 0; c < s.values.length && c < catCount; c++) {
          final x = plot.left + groupWidth * c + groupWidth / 2;
          final y = yFor(s.values[c]);
          if (!started) {
            path.moveTo(x, y);
            started = true;
          } else {
            path.lineTo(x, y);
          }
          canvas.drawCircle(Offset(x, y), math.max(1.4, 2.6 * scale), Paint()..color = color);
        }
        canvas.drawPath(path, line);
      }
    }
  }

  void _paintPie(Canvas canvas, Size size, double top, double baseFont) {
    final w = size.width;
    final h = size.height;
    if (chart.series.isEmpty) return;
    final values = chart.series.first.values;
    if (values.isEmpty) return;
    final total = values.fold<double>(0, (a, b) => a + b.abs());
    if (total <= 0) return;

    final legendItems = <MapEntry<String, Color>>[];
    final legendH = chart.legend ? 18 * _ptToPx * scale : 0.0;
    final area = Rect.fromLTRB(8 * scale, top, w - 8 * scale, h - legendH - 4 * scale);
    final radius = math.min(area.width, area.height) / 2 * 0.92;
    final center = area.center;
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      final v = values[i].abs();
      final sweep = total == 0 ? 0.0 : v / total * math.pi * 2;
      final color = Color(chart.pieColors?[i] ?? _palette[i % _palette.length]);
      canvas.drawArc(Rect.fromCircle(center: center, radius: radius), start, sweep, true, Paint()..color = color);
      final label = i < chart.categories.length ? chart.categories[i] : '项目 ${i + 1}';
      legendItems.add(MapEntry(label, color));
      start += sweep;
    }
    if (chart.legend && legendItems.isNotEmpty) {
      final totalW = w - 16 * scale;
      final perRow = math.max(1, legendItems.length);
      final itemW = totalW / perRow;
      var lx = 8 * scale;
      final ly = h - legendH + 2 * scale;
      for (final item in legendItems) {
        canvas.drawRect(Rect.fromLTWH(lx, ly + 2 * scale, 8 * scale, 8 * scale), Paint()..color = item.value);
        final tp = _tp(item.key, baseFont * 0.9, color: const Color(0xFF404040), maxWidth: itemW - 12 * scale);
        tp.paint(canvas, Offset(lx + 11 * scale, ly));
        lx += itemW;
        if (lx > w) break;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ChartPainter oldDelegate) => oldDelegate.chart != chart || oldDelegate.scale != scale;
}

class _ShapeItem extends StatelessWidget {
  const _ShapeItem({
    Key? key,
    required this.shape,
    required this.scale,
    required this.controller,
    required this.interactive,
    required this.selected,
    required this.editing,
  }) : super(key: key);

  final SlideShape shape;
  final double scale;
  final SlidesController? controller;
  final bool interactive;
  final bool selected;
  final bool editing;

  @override
  Widget build(BuildContext context) {
    if (shape.width <= 0 || shape.height <= 0) return const SizedBox.shrink();
    final fontSize = math.max(1.0, shape.fontSize * _ptToPx * scale);
    final text = shape.bullet
        ? shape.text.split('\n').map((line) => line.trim().isEmpty ? line : '•  $line').join('\n')
        : shape.text;

    final contentAlign = shape.anchor == 1
        ? Alignment.topLeft
        : shape.anchor == 2
            ? Alignment.bottomLeft
            : Alignment.centerLeft;

    Widget content;
    if (editing && controller != null) {
      content = _ShapeTextEditor(shape: shape, controller: controller!, scale: scale);
    } else if (shape.paragraphs != null && shape.paragraphs!.isNotEmpty) {
      content = Align(
        alignment: contentAlign,
        child: _RichTextBody(shape: shape, scale: scale),
      );
    } else {
      content = Align(
        alignment: contentAlign,
        child: Text(
          text,
          textAlign: shape.align == 1
              ? TextAlign.center
              : shape.align == 2
                  ? TextAlign.right
                  : shape.align == 3
                      ? TextAlign.justify
                      : TextAlign.left,
          style: TextStyle(
            fontSize: fontSize,
            color: Color(shape.color),
            fontWeight: shape.bold ? FontWeight.w700 : FontWeight.w400,
            fontStyle: shape.italic ? FontStyle.italic : FontStyle.normal,
            decoration: shape.underline ? TextDecoration.underline : TextDecoration.none,
            height: shape.lineSpacing,
            fontFamily: shape.fontFamily,
            fontFamilyFallback: const ['Microsoft YaHei', 'PingFang SC', 'Noto Sans SC', 'Noto Sans CJK SC'],
          ),
        ),
      );
    }

    final radius = shape.kind == ShapeKind.roundRect
        ? BorderRadius.circular(shape.cornerRadius * scale)
        : BorderRadius.zero;
    final hasGradient =
        shape.gradientColors != null && shape.gradientColors!.length >= 2;
    final body = Container(
      decoration: BoxDecoration(
        color: hasGradient
            ? null
            : (shape.fill == null ? null : Color(shape.fill!)),
        gradient: hasGradient
            ? _gradient(shape.gradientColors!, shape.gradientStops, shape.gradientAngle)
            : null,
        border: shape.lineColor == null || shape.kind == ShapeKind.text
            ? null
            : Border.all(color: Color(shape.lineColor!), width: math.max(0.5, shape.lineWidth * scale)),
        borderRadius: radius,
        boxShadow: shape.shadowColor == null
            ? null
            : [
                BoxShadow(
                  color: Color(shape.shadowColor!),
                  blurRadius: math.max(0, shape.shadowBlur * scale),
                  offset: Offset(shape.shadowDx * scale, shape.shadowDy * scale),
                ),
              ],
      ),
      padding: shape.kind == ShapeKind.text
          ? EdgeInsets.zero
          : EdgeInsets.symmetric(horizontal: 12 * scale, vertical: 6 * scale),
      child: shape.kind == ShapeKind.line && !editing
          ? Container(color: Color(shape.color))
          : ClipRect(child: content),
    );

    Widget decorated = body;
    if (shape.kind == ShapeKind.ellipse) {
      decorated = ClipOval(child: body);
    }

    final stacked = Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(child: decorated),
        if (selected && interactive && controller != null)
          Positioned.fill(
            child: IgnorePointer(
              child: Container(
                decoration: BoxDecoration(border: Border.all(color: Wps.primary, width: 1.2)),
              ),
            ),
          ),
        if (selected && interactive && controller != null) ...[
          _handle(Alignment.topLeft, -1, -1),
          _handle(Alignment.topRight, 1, -1),
          _handle(Alignment.bottomLeft, -1, 1),
          _handle(Alignment.bottomRight, 1, 1),
        ],
      ],
    );

    final item = shape.rotation == 0
        ? stacked
        : Transform.rotate(
            angle: shape.rotation * math.pi / 180,
            child: stacked,
          );

    return Positioned(
      left: shape.x * scale,
      top: shape.y * scale,
      width: math.max(8, shape.width * scale),
      height: math.max(4, shape.height * scale),
      child: interactive && controller != null
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => controller!.selectShape(shape.id),
              onDoubleTap: () => controller!.beginEditText(shape.id),
              onPanStart: (_) {
                controller!.selectShape(shape.id);
                controller!.beginTransform();
              },
              onPanUpdate: (details) {
                controller!.moveShape(details.delta.dx / scale, details.delta.dy / scale);
              },
              onPanEnd: (_) => controller!.endTransform(),
              child: item,
            )
          : item,
    );
  }

  Widget _handle(Alignment alignment, int sx, int sy) {
    return Positioned(
      left: sx < 0 ? -4 : null,
      right: sx > 0 ? -4 : null,
      top: sy < 0 ? -4 : null,
      bottom: sy > 0 ? -4 : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) => controller!.beginTransform(),
        onPanUpdate: (details) {
          controller!.resizeShape(details.delta.dx * sx / scale, details.delta.dy * sy / scale);
        },
        onPanEnd: (_) => controller!.endTransform(),
        child: Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: Wps.primary, width: 1.2),
          ),
        ),
      ),
    );
  }
}

const double _ptToPx = 96 / 72;

/// Renders imported OOXML paragraphs with per-run fonts, per-paragraph
/// alignment, bullet markers and spacing.
class _RichTextBody extends StatelessWidget {
  const _RichTextBody({required this.shape, required this.scale});

  final SlideShape shape;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final paragraphs = shape.paragraphs!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < paragraphs.length; i++)
          _paragraph(paragraphs[i], i == 0),
      ],
    );
  }

  Widget _paragraph(SlideTextParagraph p, bool first) {
    final runs = p.runs;
    SlideTextRun? firstRun;
    for (final r in runs) {
      if (r.text.isNotEmpty) {
        firstRun = r;
        break;
      }
    }
    final basePt = firstRun?.fontSize ?? shape.fontSize;
    final baseSize = math.max(1.0, basePt * _ptToPx * scale);
    final align = p.align == 1
        ? TextAlign.center
        : p.align == 2
            ? TextAlign.right
            : p.align == 3
                ? TextAlign.justify
                : TextAlign.left;
    final baseStyle = TextStyle(
      fontSize: baseSize,
      color: Color(firstRun?.color ?? shape.color),
      fontWeight: (firstRun?.bold ?? false) ? FontWeight.w700 : FontWeight.w400,
      fontStyle: (firstRun?.italic ?? false) ? FontStyle.italic : FontStyle.normal,
      height: p.lineSpacing <= 0 ? 1.0 : p.lineSpacing,
      fontFamily: firstRun?.fontFamily ?? shape.fontFamily,
      fontFamilyFallback: const ['Microsoft YaHei', 'PingFang SC', 'Noto Sans SC', 'Noto Sans CJK SC'],
    );
    final spans = <InlineSpan>[];
    for (final r in runs) {
      spans.add(TextSpan(
        text: r.text,
        style: baseStyle.copyWith(
          fontSize: math.max(1.0, r.fontSize * _ptToPx * scale),
          color: Color(r.color),
          fontWeight: r.bold ? FontWeight.w700 : FontWeight.w400,
          fontStyle: r.italic ? FontStyle.italic : FontStyle.normal,
          decoration: r.underline ? TextDecoration.underline : TextDecoration.none,
          fontFamily: r.fontFamily ?? shape.fontFamily,
        ),
      ));
    }
    final textSpan = TextSpan(style: baseStyle, children: spans);

    final markerWidth = 22.0;
    final indent = p.indent * scale;
    final padLeft = p.bullet ? math.max(0.0, indent - markerWidth * scale) : indent;
    Widget body = Padding(
      padding: EdgeInsets.only(
        left: padLeft,
        top: p.spaceBefore * _ptToPx * scale,
        bottom: p.spaceAfter * _ptToPx * scale,
      ),
      child: p.bullet
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: markerWidth * scale,
                  child: Text(
                    p.bulletChar,
                    textAlign: TextAlign.left,
                    style: baseStyle,
                  ),
                ),
                Expanded(
                  child: RichText(textAlign: align, text: textSpan),
                ),
              ],
            )
          : RichText(textAlign: align, text: textSpan),
    );
    return body;
  }
}

class _ShapeTextEditor extends StatefulWidget {
  const _ShapeTextEditor({required this.shape, required this.controller, required this.scale});

  final SlideShape shape;
  final SlidesController controller;
  final double scale;

  @override
  State<_ShapeTextEditor> createState() => _ShapeTextEditorState();
}

class _ShapeTextEditorState extends State<_ShapeTextEditor> {
  late final TextEditingController _text;
  late final FocusNode _focus;

  @override
  void initState() {
    super.initState();
    _text = TextEditingController(text: widget.shape.text);
    _focus = FocusNode();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
    _focus.addListener(() {
      if (!_focus.hasFocus) {
        widget.controller.endEditText();
      }
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shape = widget.shape;
    return TextField(
      controller: _text,
      focusNode: _focus,
      maxLines: null,
      expands: false,
      textAlign: shape.align == 1
          ? TextAlign.center
          : shape.align == 2
              ? TextAlign.right
              : TextAlign.left,
      style: TextStyle(
        fontSize: math.max(1, shape.fontSize * _ptToPx * widget.scale),
        color: Color(shape.color),
        fontWeight: shape.bold ? FontWeight.w700 : FontWeight.w400,
        height: shape.lineSpacing,
        fontFamily: shape.fontFamily,
      ),
      decoration: const InputDecoration(
        isCollapsed: true,
        border: InputBorder.none,
        contentPadding: EdgeInsets.zero,
      ),
      onChanged: (value) => widget.controller.setShapeText(shape.id, value),
      onSubmitted: (_) => widget.controller.endEditText(),
    );
  }
}

class _NotesBar extends StatelessWidget {
  const _NotesBar({required this.controller});

  final SlidesController controller;

  @override
  Widget build(BuildContext context) {
    final slide = controller.slide;
    return Container(
      height: 64,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Wps.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Row(
        children: [
          Text('备注', style: Wps.base(size: 11.5, color: Wps.textTertiary)),
          const SizedBox(width: 10),
          Expanded(
            child: TextFormField(
              key: ValueKey<String>('notes-${slide.id}'),
              initialValue: slide.notes,
              style: Wps.base(size: 12),
              maxLines: 2,
              decoration: const InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: '为当前幻灯片添加演讲备注…',
                hintStyle: TextStyle(color: Wps.textTertiary, fontSize: 12),
              ),
              onChanged: controller.setNotes,
            ),
          ),
        ],
      ),
    );
  }
}

/// Full screen presentation mode.
Future<void> showPresentation(BuildContext context, SlidesController controller) async {
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '放映',
    barrierColor: Colors.black,
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (context, animation, secondary) => _PresentView(controller: controller),
  );
}

class _PresentView extends StatefulWidget {
  const _PresentView({required this.controller});

  final SlidesController controller;

  @override
  State<_PresentView> createState() => _PresentViewState();
}

class _PresentViewState extends State<_PresentView> {
  late int _index;
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _index = widget.controller.presentation.selectedIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _next() {
    if (_index < widget.controller.presentation.slides.length - 1) {
      setState(() => _index++);
    }
  }

  void _prev() {
    if (_index > 0) setState(() => _index--);
  }

  @override
  Widget build(BuildContext context) {
    final presentation = widget.controller.presentation;
    final slide = presentation.slides[_index];
    return Focus(
      focusNode: _focus,
      onKey: (node, event) {
        if (event is! RawKeyDownEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.escape) {
          Navigator.of(context).pop();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowRight ||
            key == LogicalKeyboardKey.space ||
            key == LogicalKeyboardKey.pageDown) {
          _next();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.pageUp) {
          _prev();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: _next,
        onSecondaryTap: _prev,
        child: Container(
          color: Colors.black,
          child: Stack(
            children: [
              Center(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final scale = math.min(
                      constraints.maxWidth / presentation.width,
                      constraints.maxHeight / presentation.height,
                    );
                    return SizedBox(
                      width: presentation.width * scale,
                      height: presentation.height * scale,
                      child: SlideCanvas(
                        controller: null,
                        slide: slide,
                        scale: scale,
                        interactive: false,
                      ),
                    );
                  },
                ),
              ),
              Positioned(
                bottom: 18,
                right: 24,
                child: Text(
                  '${_index + 1} / ${presentation.slides.length}   ·   方向键翻页，Esc 退出',
                  style: Wps.base(size: 12, color: Colors.white54),
                ),
              ),
              Positioned(
                top: 16,
                right: 20,
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white70, size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
