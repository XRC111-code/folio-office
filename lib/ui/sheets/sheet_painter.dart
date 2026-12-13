import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../model/sheet/cell_format.dart';
import '../../model/sheet/workbook.dart';
import 'sheet_controller.dart';

/// Grid renderer. Everything is painted on a single canvas so the sheet stays
/// smooth with thousands of cells, the same approach Univer/Calc take.
class SheetGridPainter extends CustomPainter {
  SheetGridPainter({
    required this.controller,
    required this.showGridlines,
  }) : super(repaint: controller);

  final SheetController controller;
  final bool showGridlines;

  static const Color _headerBg = Color(0xFFF5F7FA);
  static const Color _headerActiveBg = Color(0xFFE8F0FE);
  static const Color _line = Color(0xFFDCE1E8);
  static const Color _headerLine = Color(0xFFC8D0DC);

  @override
  void paint(Canvas canvas, Size size) {
    final sheet = controller.sheet;
    final metrics = controller.metrics;
    final zoom = controller.zoom;
    final headerW = metrics.headerWidth;
    final headerH = metrics.headerHeight;
    final body = Rect.fromLTWH(headerW, headerH,
        math.max(0, size.width - headerW), math.max(0, size.height - headerH));

    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    if (body.width <= 0 || body.height <= 0) return;

    final firstCol = metrics.colAt(sheet, controller.scrollX + headerW);
    final lastCol = metrics.colAt(sheet, controller.scrollX + size.width);
    final firstRow = metrics.rowAt(sheet, controller.scrollY + headerH);
    final lastRow = metrics.rowAt(sheet, controller.scrollY + size.height);

    canvas.save();
    canvas.clipRect(body);

    double xOf(int col) =>
        headerW + metrics.colLeft(sheet, col) - headerW - controller.scrollX;
    double yOf(int row) =>
        headerH + metrics.rowTop(sheet, row) - headerH - controller.scrollY;

    // Scrolled cells first, frozen cells are painted afterwards so they stay on
    // top of the scrolling content.
    _paintCells(canvas, sheet, metrics, firstRow, lastRow, firstCol, lastCol,
        xOf, yOf, zoom,
        frozenPass: false);

    if (sheet.frozenRows > 0 || sheet.frozenCols > 0) {
      double xFrozen(int col) =>
          headerW + metrics.colLeft(sheet, col) - headerW;
      double yFrozen(int row) => headerH + metrics.rowTop(sheet, row) - headerH;
      final frozenLastRow = sheet.frozenRows > 0
          ? math.min(sheet.frozenRows - 1, sheet.rowCount - 1)
          : -1;
      final frozenLastCol = sheet.frozenCols > 0
          ? math.min(sheet.frozenCols - 1, sheet.colCount - 1)
          : -1;
      if (frozenLastRow >= 0) {
        _paintCells(canvas, sheet, metrics, 0, frozenLastRow, firstCol, lastCol,
            xOf, yFrozen, zoom,
            frozenPass: true);
      }
      if (frozenLastCol >= 0) {
        _paintCells(canvas, sheet, metrics, firstRow, lastRow, 0, frozenLastCol,
            xFrozen, yOf, zoom,
            frozenPass: true);
      }
      if (frozenLastRow >= 0 && frozenLastCol >= 0) {
        _paintCells(canvas, sheet, metrics, 0, frozenLastRow, 0, frozenLastCol,
            xFrozen, yFrozen, zoom,
            frozenPass: true);
      }
      final freezeLine = Paint()
        ..color = const Color(0xFF9AA6B8)
        ..strokeWidth = 1.5;
      if (frozenLastRow >= 0) {
        final y = yFrozen(sheet.frozenRows);
        canvas.drawLine(Offset(headerW, y), Offset(size.width, y), freezeLine);
      }
      if (frozenLastCol >= 0) {
        final x = xFrozen(sheet.frozenCols);
        canvas.drawLine(Offset(x, headerH), Offset(x, size.height), freezeLine);
      }
    }

    _paintSelection(canvas, sheet, metrics, xOf, yOf, size, zoom);
    canvas.restore();

    _paintHeaders(canvas, sheet, metrics, size, firstCol, lastCol, firstRow,
        lastRow, zoom);
    _paintCorner(canvas, headerW, headerH);
    _paintScrollbars(canvas, sheet, metrics, size);
  }

  void _paintCells(
    Canvas canvas,
    Sheet sheet,
    GridMetrics metrics,
    int firstRow,
    int lastRow,
    int firstCol,
    int lastCol,
    double Function(int) xOf,
    double Function(int) yOf,
    double zoom, {
    required bool frozenPass,
  }) {
    final gridPaint = Paint()
      ..color = showGridlines ? _line : const Color(0x00000000)
      ..strokeWidth = 0.6;

    for (var row = math.max(0, firstRow); row <= lastRow; row++) {
      if (row >= sheet.rowCount) break;
      final top = yOf(row);
      final height = metrics.rowHeight(sheet, row);
      if (!frozenPass && sheet.frozenRows > 0 && row < sheet.frozenRows)
        continue;
      for (var col = math.max(0, firstCol); col <= lastCol; col++) {
        if (col >= sheet.colCount) break;
        if (!frozenPass && sheet.frozenCols > 0 && col < sheet.frozenCols)
          continue;

        final left = xOf(col);
        final width = metrics.colWidth(sheet, col);
        final rect = Rect.fromLTWH(left, top, width, height);
        if (rect.right < metrics.headerWidth ||
            rect.bottom < metrics.headerHeight) continue;

        final merge = sheet.mergeAt(col, row);
        if (merge != null && (merge.col1 != col || merge.row1 != row)) continue;

        Rect cellRect = rect;
        if (merge != null) {
          cellRect = Rect.fromLTRB(
            xOf(merge.col1),
            yOf(merge.row1),
            xOf(merge.col2) + metrics.colWidth(sheet, merge.col2),
            yOf(merge.row2) + metrics.rowHeight(sheet, merge.row2),
          );
        }

        final cell = sheet.cellOrNull(col, row);
        final style = cell?.style ?? CellStyle.empty;

        if (style.fill != null) {
          canvas.drawRect(cellRect, Paint()..color = Color(style.fill!));
        } else if (frozenPass) {
          canvas.drawRect(cellRect, Paint()..color = Colors.white);
        }

        if (showGridlines) {
          canvas.drawLine(Offset(cellRect.left, cellRect.bottom),
              Offset(cellRect.right, cellRect.bottom), gridPaint);
          canvas.drawLine(Offset(cellRect.right, cellRect.top),
              Offset(cellRect.right, cellRect.bottom), gridPaint);
        }

        if (style.hasBorder) {
          final borderPaint = Paint()
            ..color = Color(style.borderColor ?? 0xFF8A94A6)
            ..strokeWidth = 1.2;
          if (style.borderFlags & 1 != 0)
            canvas.drawLine(cellRect.topLeft, cellRect.topRight, borderPaint);
          if (style.borderFlags & 2 != 0)
            canvas.drawLine(
                cellRect.topRight, cellRect.bottomRight, borderPaint);
          if (style.borderFlags & 4 != 0)
            canvas.drawLine(
                cellRect.bottomLeft, cellRect.bottomRight, borderPaint);
          if (style.borderFlags & 8 != 0)
            canvas.drawLine(cellRect.topLeft, cellRect.bottomLeft, borderPaint);
        }

        if (cell == null || cell.text.isEmpty) continue;
        _paintCellText(canvas, cell, style, cellRect, zoom);
      }
    }
  }

  void _paintCellText(
      Canvas canvas, Cell cell, CellStyle style, Rect rect, double zoom) {
    final text = formatCellValue(cell);
    if (text.isEmpty) return;
    final isNumber = cell.value is num;
    var align = style.align;
    if (align == 0 && isNumber) align = 2;

    final fontSize = (style.fontSize ?? 11) * zoom;
    final decorations = <TextDecoration>[];
    if (style.underline) decorations.add(TextDecoration.underline);
    if (style.strike) decorations.add(TextDecoration.lineThrough);

    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          color: Color(style.color ?? 0xFF1F2329),
          fontWeight: style.bold ? FontWeight.w700 : FontWeight.w400,
          fontStyle: style.italic ? FontStyle.italic : FontStyle.normal,
          decoration: decorations.isEmpty
              ? TextDecoration.none
              : TextDecoration.combine(decorations),
          fontFamily: style.fontFamily,
          fontFamilyFallback: style.fontFamily == null
              ? Wps.uiFontFallback
              : const [
                  'Microsoft YaHei',
                  'PingFang SC',
                  'Noto Sans SC',
                  'Noto Sans CJK SC'
                ],
          height: 1.2,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
      textAlign: align == 1
          ? TextAlign.center
          : (align == 2 ? TextAlign.right : TextAlign.left),
    );
    final padding = 6 * zoom;
    painter.layout(maxWidth: math.max(4, rect.width - padding * 2));
    final dx = align == 1
        ? rect.center.dx - painter.width / 2
        : align == 2
            ? rect.right - padding - painter.width
            : rect.left + padding + style.indent * 8 * zoom;
    var dy = rect.center.dy - painter.height / 2;
    if (style.verticalAlign == 1) dy = rect.top + 3 * zoom;
    if (style.verticalAlign == 2) dy = rect.bottom - painter.height - 3 * zoom;
    canvas.save();
    canvas.clipRect(rect.deflate(0.5));
    painter.paint(canvas, Offset(dx, dy));
    canvas.restore();
  }

  void _paintSelection(
    Canvas canvas,
    Sheet sheet,
    GridMetrics metrics,
    double Function(int) xOf,
    double Function(int) yOf,
    Size size,
    double zoom,
  ) {
    final sel = controller.selection;
    final left = xOf(sel.minCol);
    final top = yOf(sel.minRow);
    final right = xOf(sel.maxCol) + metrics.colWidth(sheet, sel.maxCol);
    final bottom = yOf(sel.maxRow) + metrics.rowHeight(sheet, sel.maxRow);

    final selRect = Rect.fromLTRB(left, top, right, bottom);
    canvas.drawRect(selRect, Paint()..color = const Color(0x141B6FF3));

    // Active cell gets a white background so its content stays readable.
    final activeRect = Rect.fromLTWH(
      xOf(controller.activeCol),
      yOf(controller.activeRow),
      metrics.colWidth(sheet, controller.activeCol),
      metrics.rowHeight(sheet, controller.activeRow),
    );
    final activeCell =
        sheet.cellOrNull(controller.activeCol, controller.activeRow);
    final activeFill = activeCell?.style.fill;
    if (activeFill == null) {
      canvas.drawRect(activeRect, Paint()..color = Colors.white);
      if (activeCell != null && activeCell.text.isNotEmpty) {
        _paintCellText(canvas, activeCell, activeCell.style, activeRect, zoom);
      }
    }

    final borderPaint = Paint()
      ..color = Wps.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    canvas.drawRect(selRect.deflate(0.8), borderPaint);
    if (!sel.isSingle) {
      canvas.drawRect(
          activeRect.deflate(0.8),
          Paint()
            ..color = const Color(0x661B6FF3)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1);
    }

    // Fill handle
    final handle = Rect.fromCenter(
        center: Offset(right, bottom), width: 7 * zoom, height: 7 * zoom);
    canvas.drawRect(handle, Paint()..color = Wps.primary);
    canvas.drawRect(
        handle,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1);
  }

  void _paintHeaders(
    Canvas canvas,
    Sheet sheet,
    GridMetrics metrics,
    Size size,
    int firstCol,
    int lastCol,
    int firstRow,
    int lastRow,
    double zoom,
  ) {
    final headerW = metrics.headerWidth;
    final headerH = metrics.headerHeight;
    final sel = controller.selection;

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, headerH));
    canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, headerH), Paint()..color = _headerBg);
    for (var col = firstCol; col <= lastCol; col++) {
      if (col >= sheet.colCount) break;
      final x =
          headerW + metrics.colLeft(sheet, col) - headerW - controller.scrollX;
      final w = metrics.colWidth(sheet, col);
      if (x + w < headerW) continue;
      final inSelection = col >= sel.minCol && col <= sel.maxCol;
      if (inSelection) {
        canvas.drawRect(
            Rect.fromLTWH(x, 0, w, headerH), Paint()..color = _headerActiveBg);
      }
      canvas.drawLine(Offset(x + w, 0), Offset(x + w, headerH),
          Paint()..color = _headerLine);
      _paintHeaderText(canvas, CellRef.columnName(col),
          Rect.fromLTWH(x, 0, w, headerH), zoom, inSelection);
    }
    if (sheet.frozenCols > 0) {
      for (var col = 0;
          col < math.min(sheet.frozenCols, sheet.colCount);
          col++) {
        final x = headerW + metrics.colLeft(sheet, col) - headerW;
        final w = metrics.colWidth(sheet, col);
        final inSelection = col >= sel.minCol && col <= sel.maxCol;
        canvas.drawRect(Rect.fromLTWH(x, 0, w, headerH),
            Paint()..color = inSelection ? _headerActiveBg : _headerBg);
        canvas.drawLine(Offset(x + w, 0), Offset(x + w, headerH),
            Paint()..color = _headerLine);
        _paintHeaderText(canvas, CellRef.columnName(col),
            Rect.fromLTWH(x, 0, w, headerH), zoom, inSelection);
      }
    }
    canvas.drawLine(Offset(0, headerH - 0.5), Offset(size.width, headerH - 0.5),
        Paint()..color = _headerLine);
    canvas.restore();

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, headerW, size.height));
    canvas.drawRect(
        Rect.fromLTWH(0, 0, headerW, size.height), Paint()..color = _headerBg);
    for (var row = firstRow; row <= lastRow; row++) {
      if (row >= sheet.rowCount) break;
      final y =
          headerH + metrics.rowTop(sheet, row) - headerH - controller.scrollY;
      final h = metrics.rowHeight(sheet, row);
      if (y + h < headerH) continue;
      final inSelection = row >= sel.minRow && row <= sel.maxRow;
      if (inSelection) {
        canvas.drawRect(
            Rect.fromLTWH(0, y, headerW, h), Paint()..color = _headerActiveBg);
      }
      canvas.drawLine(Offset(0, y + h), Offset(headerW, y + h),
          Paint()..color = _headerLine);
      _paintHeaderText(canvas, '${row + 1}', Rect.fromLTWH(0, y, headerW, h),
          zoom, inSelection);
    }
    if (sheet.frozenRows > 0) {
      for (var row = 0;
          row < math.min(sheet.frozenRows, sheet.rowCount);
          row++) {
        final y = headerH + metrics.rowTop(sheet, row) - headerH;
        final h = metrics.rowHeight(sheet, row);
        final inSelection = row >= sel.minRow && row <= sel.maxRow;
        canvas.drawRect(Rect.fromLTWH(0, y, headerW, h),
            Paint()..color = inSelection ? _headerActiveBg : _headerBg);
        canvas.drawLine(Offset(0, y + h), Offset(headerW, y + h),
            Paint()..color = _headerLine);
        _paintHeaderText(canvas, '${row + 1}', Rect.fromLTWH(0, y, headerW, h),
            zoom, inSelection);
      }
    }
    canvas.drawLine(Offset(headerW - 0.5, 0),
        Offset(headerW - 0.5, size.height), Paint()..color = _headerLine);
    canvas.restore();
  }

  void _paintHeaderText(
      Canvas canvas, String text, Rect rect, double zoom, bool active) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: 10.5 * zoom,
          color: active ? Wps.primary : Wps.textSecondary,
          fontWeight: active ? FontWeight.w600 : FontWeight.w400,
          fontFamily: Wps.uiFont,
          fontFamilyFallback: Wps.uiFontFallback,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: rect.width);
    painter.paint(
      canvas,
      Offset(rect.center.dx - painter.width / 2,
          rect.center.dy - painter.height / 2),
    );
  }

  void _paintCorner(Canvas canvas, double headerW, double headerH) {
    final rect = Rect.fromLTWH(0, 0, headerW, headerH);
    canvas.drawRect(rect, Paint()..color = const Color(0xFFEFF2F6));
    canvas.drawLine(Offset(headerW - 0.5, 0), Offset(headerW - 0.5, headerH),
        Paint()..color = _headerLine);
    canvas.drawLine(Offset(0, headerH - 0.5), Offset(headerW, headerH - 0.5),
        Paint()..color = _headerLine);
    final path = Path()
      ..moveTo(headerW - 12, headerH - 6)
      ..lineTo(headerW - 6, headerH - 6)
      ..lineTo(headerW - 6, headerH - 12)
      ..close();
    canvas.drawPath(path, Paint()..color = const Color(0xFFB4BECA));
  }

  void _paintScrollbars(
      Canvas canvas, Sheet sheet, GridMetrics metrics, Size size) {
    final contentWidth =
        metrics.colLeft(sheet, sheet.colCount) - metrics.headerWidth;
    final contentHeight =
        metrics.rowTop(sheet, sheet.rowCount) - metrics.headerHeight;
    final viewW = size.width - metrics.headerWidth;
    final viewH = size.height - metrics.headerHeight;

    if (contentHeight > viewH && viewH > 20) {
      final trackH = viewH;
      final thumbH = math.max(28.0, trackH * viewH / contentHeight);
      final maxScroll = contentHeight - viewH;
      final top = metrics.headerHeight +
          (maxScroll <= 0
              ? 0
              : controller.scrollY / maxScroll * (trackH - thumbH));
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(size.width - 7, top, 5, thumbH),
        const Radius.circular(3),
      );
      canvas.drawRRect(rect, Paint()..color = const Color(0x33000000));
    }
    if (contentWidth > viewW && viewW > 20) {
      final trackW = viewW;
      final thumbW = math.max(28.0, trackW * viewW / contentWidth);
      final maxScroll = contentWidth - viewW;
      final left = metrics.headerWidth +
          (maxScroll <= 0
              ? 0
              : controller.scrollX / maxScroll * (trackW - thumbW));
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, size.height - 7, thumbW, 5),
        const Radius.circular(3),
      );
      canvas.drawRRect(rect, Paint()..color = const Color(0x33000000));
    }
  }

  @override
  bool shouldRepaint(covariant SheetGridPainter oldDelegate) => true;
}
