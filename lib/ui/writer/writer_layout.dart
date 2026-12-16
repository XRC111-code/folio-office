import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/units.dart';
import '../../model/text/text_document.dart';
import 'writer_controller.dart';

class PlacedBlock {
  PlacedBlock({
    required this.block,
    required this.top,
    required this.left,
    required this.width,
    required this.height,
    required this.isList,
    this.tableRowStart,
    this.tableRowEnd,
  });

  final DocBlock block;
  final double top;
  final double left;
  final double width;
  final double height;
  final bool isList;

  /// When [block] is a table that was split across pages, the half-open row
  /// range rendered by this placement (null = all rows).
  final int? tableRowStart;
  final int? tableRowEnd;

  String get id => block.id;
}

class WriterPageLayout {
  WriterPageLayout(this.index);

  final int index;
  final List<PlacedBlock> blocks = <PlacedBlock>[];

  /// 1-based number drawn in the page footer.
  int number = 1;
}

/// Paginates a document into physical pages.
///
/// Blocks are measured with the same [TextSpan] the editor renders, so page
/// breaks match what the user sees. A block never splits across pages, which is
/// what LibreOffice does for table rows and what we do for paragraphs too.
class WriterLayout {
  WriterLayout({
    required this.pages,
    required this.zoom,
    required this.pageWidth,
    required this.pageHeight,
    required this.marginLeft,
    required this.marginTop,
    required this.contentWidth,
    required this.contentHeight,
    required this.setup,
  });

  final List<WriterPageLayout> pages;
  final double zoom;
  final double pageWidth;
  final double pageHeight;
  final double marginLeft;
  final double marginTop;
  final double contentWidth;
  final double contentHeight;
  final PageSetup setup;

  static const double listIndent = 24;
  static const double lineGap = 20;

  static WriterLayout compute(TextDocument document, double zoom) {
    final setup = document.pageSetup;
    final pageWidth = setup.widthPx * zoom;
    final pageHeight = setup.heightPx * zoom;
    final marginLeft = Units.ptToPx(setup.marginLeftPt) * zoom;
    final marginTop = Units.ptToPx(setup.marginTopPt) * zoom;
    final contentWidth = math.max(40.0, pageWidth - marginLeft - Units.ptToPx(setup.marginRightPt) * zoom);
    final contentHeight = math.max(40.0, pageHeight - marginTop - Units.ptToPx(setup.marginBottomPt) * zoom);

    final pages = <WriterPageLayout>[WriterPageLayout(0)];
    var page = pages.first;
    var y = 0.0;

    void newPage() {
      page = WriterPageLayout(pages.length);
      pages.add(page);
      y = 0;
    }

    for (final block in document.blocks) {
      if (block is ParagraphBlock && block.type == BlockType.pageBreak) {
        newPage();
        continue;
      }
      if (block is ParagraphBlock && block.pageBreakBefore && page.blocks.isNotEmpty) {
        newPage();
      }

      if (block is TableBlock && block.rows.isNotEmpty) {
        final heights = computeTableRowHeights(block, contentWidth, zoom);
        var row = 0;
        var firstChunk = true;
        final headerCount = block.headerRowCount.clamp(0, heights.length);
        var headerH = 0.0;
        for (var h = 0; h < headerCount; h++) {
          headerH += heights[h];
        }
        while (row < heights.length) {
          final repeatHeader = !firstChunk && headerCount > 0;
          final reserve = repeatHeader ? headerH : 0.0;
          final available = contentHeight - y - reserve;
          var end = row;
          var sum = 0.0;
          while (end < heights.length && sum + heights[end] <= available + 0.01) {
            sum += heights[end];
            end++;
          }
          // Do not split through a vertically merged cell.
          if (end < heights.length) {
            for (var r = row; r < end; r++) {
              for (final cell in block.rows[r]) {
                if (cell.rowSpan > 1 && r + cell.rowSpan > end) {
                  if (r > row) end = r;
                  break;
                }
              }
            }
            sum = 0;
            for (var r = row; r < end; r++) {
              sum += heights[r];
            }
          }
          if (end == row) {
            if (page.blocks.isEmpty) {
              sum = heights[row];
              end = row + 1;
            } else {
              newPage();
              continue;
            }
          }
          if (repeatHeader) {
            page.blocks.add(PlacedBlock(
              block: block,
              top: y,
              left: marginLeft,
              width: contentWidth,
              height: headerH + 2,
              isList: false,
              tableRowStart: 0,
              tableRowEnd: headerCount,
            ));
            y += headerH;
          }
          page.blocks.add(PlacedBlock(
            block: block,
            top: y,
            left: marginLeft,
            width: contentWidth,
            height: sum + 2,
            isList: false,
            tableRowStart: row,
            tableRowEnd: end,
          ));
          y += sum + 2;
          row = end;
          firstChunk = false;
          if (row < heights.length) newPage();
        }
        continue;
      }

      final isList = block is ParagraphBlock && block.isList;
      final indent = block is ParagraphBlock ? block.indentLeftPt * zoom : 0.0;
      final listInset = isList ? listIndent * zoom : 0.0;
      final width = math.max(20.0, contentWidth - indent - listInset);
      final height = _measureBlock(block, document, width, zoom);
      final spaceBefore = block is ParagraphBlock ? block.spaceBeforePt * zoom : 0.0;
      final spaceAfter = block is ParagraphBlock ? block.spaceAfterPt * zoom : 0.0;

      if (page.blocks.isNotEmpty && y + spaceBefore + height > contentHeight) {
        newPage();
      }
      if (page.blocks.isNotEmpty) y += spaceBefore;
      final top = y;
      page.blocks.add(PlacedBlock(
        block: block,
        top: top,
        left: marginLeft + indent + listInset,
        width: width,
        height: height,
        isList: isList,
      ));
      y += height + spaceAfter;
    }

    for (var i = 0; i < pages.length; i++) {
      pages[i].number = i + 1;
    }
    document.cachedPages = pages.length;

    return WriterLayout(
      pages: pages,
      zoom: zoom,
      pageWidth: pageWidth,
      pageHeight: pageHeight,
      marginLeft: marginLeft,
      marginTop: marginTop,
      contentWidth: contentWidth,
      contentHeight: contentHeight,
      setup: setup,
    );
  }

  static double _measureBlock(DocBlock block, TextDocument document, double width, double zoom) {
    if (block is TableBlock) {
      final heights = computeTableRowHeights(block, width, zoom);
      final total = heights.fold<double>(0, (a, b) => a + b);
      return math.max(tableRowHeight * zoom, total) + 2;
    }
    if (block is ImageBlock) {
      final w = block.width * zoom;
      final scale = w > width && w > 0 ? width / w : 1.0;
      return block.height * zoom * scale + 8 * zoom;
    }
    if (block is! ParagraphBlock) return 0;
    final span = paragraphDisplaySpan(block, document, zoom: zoom);
    final painter = TextPainter(
      text: span,
      textDirection: TextDirection.ltr,
      textAlign: _textAlign(block.align),
      strutStyle: StrutStyle(
        fontSize: blockFontPx(block, zoom: zoom),
        height: block.lineHeight,
      ),
      maxLines: null,
    );
    painter.layout(maxWidth: width);
    final height = painter.height;
    final minLine = blockFontPx(block, zoom: zoom) * block.lineHeight;
    var total = math.max(minLine, height);
    if (block.bottomBorderColor != null && block.bottomBorderWidthPt > 0) {
      total += (block.bottomBorderSpacePt + block.bottomBorderWidthPt) * 96 / 72 * zoom;
    }
    return total;
  }

  /// Column widths in pixels for a table laid out at [totalWidth].
  static List<double> computeColumnWidths(TableBlock table, double totalWidth) {
    var cols = 0;
    for (final r in table.rows) {
      var n = 0;
      for (final c in r) {
        n += c.colSpan < 1 ? 1 : c.colSpan;
      }
      cols = math.max(cols, n);
    }
    if (cols < 1) cols = 1;
    final pts = table.columnWidthsPt;
    if (pts != null && pts.length >= cols) {
      final values = pts.sublist(0, cols).map((e) => e <= 0 ? 1.0 : e).toList();
      final sum = values.fold<double>(0, (a, b) => a + b);
      if (sum > 0) {
        final scale = totalWidth / sum;
        return values.map((e) => e * scale).toList();
      }
    }
    return List<double>.filled(cols, totalWidth / cols);
  }

  /// Row heights derived from cell text wrapping (min 28 px at zoom 1).
  static List<double> computeTableRowHeights(TableBlock table, double totalWidth, double zoom) {
    final widths = computeColumnWidths(table, totalWidth);
    final result = <double>[];
    for (final row in table.rows) {
      var h = tableRowHeight * zoom;
      var col = 0;
      for (final cell in row) {
        final span = cell.colSpan < 1 ? 1 : cell.colSpan;
        if (!cell.covered) {
          var cellWidth = 0.0;
          for (var k = 0; k < span && col + k < widths.length; k++) {
            cellWidth += widths[col + k];
          }
          final inner = math.max(12.0, cellWidth - 12 * zoom);
          final painter = TextPainter(
            text: TextSpan(
              text: cell.text,
              style: TextStyle(
                fontSize: 10.5 * zoom,
                height: 1.35,
                fontFamily: 'Microsoft YaHei',
              ),
            ),
            textDirection: TextDirection.ltr,
            maxLines: null,
          )..layout(maxWidth: inner);
          h = math.max(h, painter.height + 10 * zoom);
        }
        col += span;
      }
      result.add(h);
    }
    // Vertically merged cells need the combined height of their rows.
    for (var r = 0; r < table.rows.length; r++) {
      final row = table.rows[r];
      var col = 0;
      for (final cell in row) {
        final spanX = cell.colSpan < 1 ? 1 : cell.colSpan;
        final spanY = cell.rowSpan < 1 ? 1 : cell.rowSpan;
        if (!cell.covered && spanY > 1 && r + spanY <= result.length) {
          var cellWidth = 0.0;
          for (var k = 0; k < spanX && col + k < widths.length; k++) {
            cellWidth += widths[col + k];
          }
          final inner = math.max(12.0, cellWidth - 12 * zoom);
          final painter = TextPainter(
            text: TextSpan(
              text: cell.text,
              style: TextStyle(fontSize: 10.5 * zoom, height: 1.35),
            ),
            textDirection: TextDirection.ltr,
            maxLines: null,
          )..layout(maxWidth: inner);
          final needed = painter.height + 10 * zoom;
          var have = 0.0;
          for (var k = 0; k < spanY; k++) {
            have += result[r + k];
          }
          if (needed > have) result[r + spanY - 1] += needed - have;
        }
        col += spanX;
      }
    }
    return result;
  }

  static TextAlign _textAlign(int align) {
    switch (align) {
      case TextAlignKind.center:
        return TextAlign.center;
      case TextAlignKind.right:
        return TextAlign.right;
      case TextAlignKind.justify:
        return TextAlign.justify;
      default:
        return TextAlign.left;
    }
  }

  static const double tableRowHeight = 28;
}
