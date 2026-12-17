import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../model/text/text_document.dart';
import 'writer_controller.dart';
import 'writer_layout.dart';

/// Paginated WYSIWYG view for the Writer module.
class WriterView extends StatefulWidget {
  const WriterView({Key? key, required this.controller}) : super(key: key);

  final WriterController controller;

  @override
  State<WriterView> createState() => _WriterViewState();
}

class _WriterViewState extends State<WriterView> {
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focusFirstParagraph());
  }

  void _focusFirstParagraph() {
    final doc = widget.controller.document;
    for (final block in doc.blocks) {
      if (block is ParagraphBlock && block.type != BlockType.pageBreak) {
        widget.controller.activate(block.id);
        widget.controller.focusFor(block.id).requestFocus();
        return;
      }
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        final doc = controller.document;
        final layout = WriterLayout.compute(doc, controller.zoom);
        return Container(
          color: Wps.canvas,
          child: Column(
            children: [
              if (controller.showRuler)
                LayoutBuilder(
                  builder: (context, constraints) {
                    final pageLeft = math.max(
                        24.0, (constraints.maxWidth - layout.pageWidth) / 2);
                    return _RulerBar(
                        pageLeft: pageLeft,
                        pageWidth: layout.pageWidth,
                        zoom: controller.zoom);
                  },
                ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, viewport) {
                    // A4 is wider than a phone screen: keep the page intact and
                    // let the canvas scroll sideways instead of squeezing it.
                    final pad = math.max(
                        24.0, (viewport.maxWidth - layout.pageWidth) / 2);
                    return Scrollbar(
                      controller: _scroll,
                      child: SingleChildScrollView(
                        controller: _scroll,
                        padding: const EdgeInsets.symmetric(vertical: 22),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: pad),
                            child: Column(
                              children: [
                                for (final page in layout.pages)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                        bottom: WriterLayout.lineGap),
                                    child: _PageView(
                                      layout: layout,
                                      page: page,
                                      controller: controller,
                                      onEmptyTap: _focusFirstParagraph,
                                    ),
                                  ),
                                const SizedBox(height: 40),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RulerBar extends StatelessWidget {
  const _RulerBar(
      {required this.pageLeft, required this.pageWidth, required this.zoom});

  final double pageLeft;
  final double pageWidth;
  final double zoom;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 22,
      decoration: const BoxDecoration(
        color: Color(0xFFF7F8FA),
        border: Border(bottom: BorderSide(color: Wps.border)),
      ),
      child: CustomPaint(
        painter:
            _RulerPainter(pageLeft: pageLeft, pageWidth: pageWidth, zoom: zoom),
        size: Size.infinite,
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  _RulerPainter(
      {required this.pageLeft, required this.pageWidth, required this.zoom});

  final double pageLeft;
  final double pageWidth;
  final double zoom;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFFB9C1CD);
    final textStyle = Wps.base(size: 9, color: Wps.textTertiary);
    final cm = 96 / 2.54 * zoom;
    canvas.drawRect(Rect.fromLTWH(pageLeft, 0, pageWidth, size.height),
        Paint()..color = Colors.white.withOpacity(0.65));
    final start = pageLeft;
    final end = pageLeft + pageWidth;
    var i = 0;
    for (var x = start; x <= end; x += cm) {
      final isMajor = i % 2 == 0;
      canvas.drawRect(
        Rect.fromLTWH(x, isMajor ? 5 : 11, 1, size.height - (isMajor ? 5 : 11)),
        paint,
      );
      if (i % 4 == 0 && i > 0) {
        final tp = TextPainter(
          text: TextSpan(text: '${i ~/ 2}', style: textStyle),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + 2, 2));
      }
      i++;
    }
    canvas.drawRect(Rect.fromLTWH(start, size.height - 1, pageWidth, 1), paint);
  }

  @override
  bool shouldRepaint(covariant _RulerPainter oldDelegate) =>
      oldDelegate.pageLeft != pageLeft ||
      oldDelegate.pageWidth != pageWidth ||
      oldDelegate.zoom != zoom;
}

class _PageView extends StatelessWidget {
  const _PageView({
    required this.layout,
    required this.page,
    required this.controller,
    required this.onEmptyTap,
  });

  final WriterLayout layout;
  final WriterPageLayout page;
  final WriterController controller;
  final VoidCallback onEmptyTap;

  @override
  Widget build(BuildContext context) {
    final doc = controller.document;
    final zoom = layout.zoom;
    return Container(
      width: layout.pageWidth,
      height: layout.pageHeight,
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.13),
              blurRadius: 12,
              offset: const Offset(0, 3)),
          BoxShadow(
              color: Colors.black.withOpacity(0.05),
              blurRadius: 2,
              offset: const Offset(0, 1)),
        ],
      ),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: onEmptyTap,
        child: Stack(
          children: [
            Positioned(
              left: layout.marginLeft,
              right: layout.marginLeft,
              top: layout.marginTop * 0.42,
              child: Text(
                doc.headerText.isEmpty ? '' : doc.headerText,
                textAlign: doc.headerAlign == 1
                    ? TextAlign.center
                    : doc.headerAlign == 2
                        ? TextAlign.right
                        : TextAlign.left,
                style: Wps.base(size: 9 * zoom, color: Wps.textTertiary),
              ),
            ),
            Positioned(
              left: layout.marginLeft,
              right: layout.marginLeft,
              bottom: layout.marginTop * 0.4,
              child: Row(
                mainAxisAlignment: doc.footerAlign == 2
                    ? MainAxisAlignment.end
                    : doc.footerAlign == 1
                        ? MainAxisAlignment.center
                        : MainAxisAlignment.start,
                children: [
                  if (doc.footerText.isNotEmpty)
                    Text(doc.footerText,
                        style:
                            Wps.base(size: 9 * zoom, color: Wps.textTertiary)),
                  if (doc.footerText.isNotEmpty && doc.showPageNumber)
                    const SizedBox(width: 12),
                  if (doc.showPageNumber)
                    Text('第 ${page.number} 页',
                        style:
                            Wps.base(size: 9 * zoom, color: Wps.textTertiary)),
                ],
              ),
            ),
            for (final placed in page.blocks)
              Positioned(
                left: placed.left,
                top: layout.marginTop + placed.top,
                width: placed.isList
                    ? placed.width + WriterLayout.listIndent * zoom
                    : placed.width,
                child: _BlockView(
                    placed: placed, controller: controller, zoom: zoom),
              ),
          ],
        ),
      ),
    );
  }
}

class _BlockView extends StatelessWidget {
  const _BlockView(
      {required this.placed, required this.controller, required this.zoom});

  final PlacedBlock placed;
  final WriterController controller;
  final double zoom;

  @override
  Widget build(BuildContext context) {
    final block = placed.block;
    if (block is TableBlock) {
      return _TableEditor(
          table: block,
          document: controller.document,
          zoom: zoom,
          rowStart: placed.tableRowStart ?? 0,
          rowEnd: placed.tableRowEnd ?? block.rows.length);
    }
    if (block is ImageBlock) {
      final w = math.min(block.width * zoom, placed.width);
      final h = block.width > 0 ? block.height * zoom * (w / (block.width * zoom)) : block.height * zoom;
      return Center(
        child: Padding(
          padding: EdgeInsets.only(bottom: 4 * zoom),
          child: Image.memory(
            block.bytes,
            width: math.max(1, w),
            height: math.max(1, h),
            fit: BoxFit.contain,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          ),
        ),
      );
    }
    final paragraph = block as ParagraphBlock;
    final borderExtra = paragraph.bottomBorderColor != null && paragraph.bottomBorderWidthPt > 0
        ? (paragraph.bottomBorderSpacePt + paragraph.bottomBorderWidthPt) * 96 / 72 * zoom
        : 0.0;
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (placed.isList)
          SizedBox(
            width: WriterLayout.listIndent * zoom,
            child: Padding(
              padding: EdgeInsets.only(top: 1 * zoom),
              child: Text(
                paragraph.type == BlockType.bullet
                    ? '•'
                    : '${_listNumber(paragraph)}.',
                style: Wps.base(
                  size: blockFontPx(paragraph, zoom: zoom) * 0.92,
                  color: Wps.text,
                ),
              ),
            ),
          ),
        if (paragraph.type == BlockType.quote)
          Container(
              width: 3,
              height: math.max(12, placed.height - 2),
              color: const Color(0xFFC9D3E0)),
        if (paragraph.type == BlockType.quote) SizedBox(width: 8 * zoom),
        Expanded(
          child: SizedBox(
            height: math.max(placed.height - borderExtra, 16),
            child: _ParagraphField(block: paragraph, controller: controller),
          ),
        ),
      ],
    );
    if (borderExtra <= 0) return row;
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: Color(paragraph.bottomBorderColor!),
            width: paragraph.bottomBorderWidthPt * 96 / 72 * zoom,
          ),
        ),
      ),
      padding: EdgeInsets.only(bottom: paragraph.bottomBorderSpacePt * 96 / 72 * zoom),
      child: row,
    );
  }

  String _listNumber(ParagraphBlock block) {
    final index = controller.document.blocks.indexOf(block);
    var count = 1;
    for (var i = index - 1; i >= 0; i--) {
      final prev = controller.document.blocks[i];
      if (prev is ParagraphBlock && prev.type == BlockType.numbered) {
        count++;
      } else {
        break;
      }
    }
    return '$count';
  }
}

class _ParagraphField extends StatefulWidget {
  const _ParagraphField({required this.block, required this.controller});

  final ParagraphBlock block;
  final WriterController controller;

  @override
  State<_ParagraphField> createState() => _ParagraphFieldState();
}

class _ParagraphFieldState extends State<_ParagraphField> {
  late RichTextController _editor;
  late FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _editor = widget.controller.editorFor(widget.block);
    _focusNode = widget.controller.focusFor(widget.block.id);
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(covariant _ParagraphField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.block.id != widget.block.id ||
        oldWidget.controller != widget.controller) {
      _focusNode.removeListener(_onFocusChanged);
      _editor = widget.controller.editorFor(widget.block);
      _focusNode = widget.controller.focusFor(widget.block.id);
      _focusNode.addListener(_onFocusChanged);
    }
  }

  void _onFocusChanged() {
    if (_focusNode.hasFocus) {
      widget.controller.activate(widget.block.id);
    } else {
      widget.controller.endTypingBurst();
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final doc = widget.controller.document;
    final zoom = widget.controller.zoom;
    final style = charTextStyle(
      widget.block.base,
      doc,
      widget.block.type,
      zoom: zoom,
      lineHeight: widget.block.lineHeight,
    );
    final align = widget.block.align == TextAlignKind.center
        ? TextAlign.center
        : widget.block.align == TextAlignKind.right
            ? TextAlign.right
            : widget.block.align == TextAlignKind.justify
                ? TextAlign.justify
                : TextAlign.left;

    if (!_focusNode.hasFocus) {
      return Focus(
        focusNode: _focusNode,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            widget.controller.activate(widget.block.id);
            _focusNode.requestFocus();
          },
          child: RichText(
            textAlign: align,
            text: paragraphDisplaySpan(widget.block, doc, zoom: zoom),
          ),
        ),
      );
    }

    return TextField(
      controller: _editor,
      focusNode: _focusNode,
      maxLines: null,
      style: style,
      strutStyle: StrutStyle(
        fontSize: blockFontPx(widget.block, zoom: zoom),
        height: widget.block.lineHeight,
      ),
      textAlign: align,
      textAlignVertical: TextAlignVertical.top,
      cursorColor: Wps.primary,
      cursorWidth: 1.3,
      cursorHeight: blockFontPx(widget.block, zoom: zoom) * 1.25,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      decoration: const InputDecoration(
        isCollapsed: true,
        border: InputBorder.none,
        contentPadding: EdgeInsets.zero,
        hintText: '',
      ),
      onTap: () => widget.controller.activate(widget.block.id),
    );
  }
}

/// Editable table block. Cells use plain text, which keeps the model simple
/// while still round-tripping through DOCX tables.
class _TableEditor extends StatelessWidget {
  const _TableEditor({
    required this.table,
    required this.document,
    required this.zoom,
    this.rowStart = 0,
    this.rowEnd,
  });

  final TableBlock table;
  final TextDocument document;
  final double zoom;
  final int rowStart;
  final int? rowEnd;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        final widths = WriterLayout.computeColumnWidths(table, totalWidth);
        final allHeights = WriterLayout.computeTableRowHeights(table, totalWidth, zoom);
        final end = (rowEnd ?? table.rows.length).clamp(0, table.rows.length);
        final start = rowStart.clamp(0, end);
        final heights = allHeights.sublist(start, end);
        final xOffsets = <double>[];
        var x = 0.0;
        for (final w in widths) {
          xOffsets.add(x);
          x += w;
        }
        final yOffsets = <double>[];
        var y = 0.0;
        for (final h in heights) {
          yOffsets.add(y);
          y += h;
        }
        final children = <Widget>[];
        for (var r = start; r < end; r++) {
          final row = table.rows[r];
          var col = 0;
          for (var idx = 0; idx < row.length; idx++) {
            final cell = row[idx];
            final spanX = cell.colSpan < 1 ? 1 : cell.colSpan;
            final spanY = cell.rowSpan < 1 ? 1 : cell.rowSpan;
            if (!cell.covered) {
              var width = 0.0;
              for (var k = 0; k < spanX && col + k < widths.length; k++) {
                width += widths[col + k];
              }
              var height = 0.0;
              final lastRow = math.min(r + spanY, end) - start;
              for (var k = r - start; k < lastRow; k++) {
                height += heights[k];
              }
              children.add(Positioned(
                left: col < xOffsets.length ? xOffsets[col] : 0,
                top: yOffsets[r - start],
                width: width,
                height: height,
                child: _tableCell(cell, r, idx),
              ));
            }
            col += spanX;
          }
        }
        return SizedBox(
          height: y,
          width: totalWidth,
          child: Stack(children: children),
        );
      },
    );
  }

  Widget _tableCell(TableCellData cell, int r, int idx) {
    final isHeader = r == 0 && table.headerRow;
    final fill = cell.fill ?? (isHeader ? 0xFFEDF2FB : 0xFFFFFFFF);
    return Container(
      decoration: BoxDecoration(
        color: Color(fill),
        border: const Border(
          left: BorderSide(color: Color(0xFFBFC8D6), width: 0.8),
          top: BorderSide(color: Color(0xFFBFC8D6), width: 0.8),
          right: BorderSide(color: Color(0xFFBFC8D6), width: 0.8),
          bottom: BorderSide(color: Color(0xFFBFC8D6), width: 0.8),
        ),
      ),
      padding: EdgeInsets.symmetric(horizontal: 6 * zoom, vertical: 3 * zoom),
      alignment: cell.align == 1
          ? Alignment.center
          : cell.align == 2
              ? Alignment.centerRight
              : Alignment.centerLeft,
      child: _CellField(
        key: ValueKey<String>('${table.id}-$r-$idx'),
        table: table,
        row: r,
        col: idx,
        document: document,
        zoom: zoom,
        bold: cell.bold || isHeader,
        color: cell.color,
        align: cell.align,
      ),
    );
  }
}

class _CellField extends StatelessWidget {
  const _CellField({
    Key? key,
    required this.table,
    required this.row,
    required this.col,
    required this.document,
    required this.zoom,
    required this.bold,
    this.color,
    this.align = 0,
  }) : super(key: key);

  final TableBlock table;
  final int row;
  // Index into the sparse row list (not the grid column when cells are merged).
  final int col;
  final TextDocument document;
  final double zoom;
  final bool bold;
  final int? color;
  final int align;

  TableCellData _cellAt() {
    final r = table.rows[row];
    if (col < r.length) return r[col];
    return TableCellData();
  }

  @override
  Widget build(BuildContext context) {
    final cell = _cellAt();
    return TextFormField(
      initialValue: cell.text,
      style: Wps.base(
        size: 10.5 * zoom,
        color: color == null ? Wps.text : Color(color!),
        weight: bold ? FontWeight.w600 : FontWeight.w400,
      ),
      textAlign: align == 1
          ? TextAlign.center
          : align == 2
              ? TextAlign.right
              : TextAlign.left,
      decoration: const InputDecoration(
        isCollapsed: true,
        border: InputBorder.none,
        contentPadding: EdgeInsets.zero,
      ),
      maxLines: null,
      keyboardType: TextInputType.multiline,
      onChanged: (value) {
        document.pushUndo('编辑表格', coalesceMs: 1200);
        cell.text = value;
        document.touch(notify: false);
      },
    );
  }
}
