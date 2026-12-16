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
