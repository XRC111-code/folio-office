import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../model/sheet/cell_format.dart';
import '../../model/sheet/workbook.dart';

class GridMetrics {
  const GridMetrics({
    required this.zoom,
    required this.headerHeight,
    required this.headerWidth,
  });

  final double zoom;
  final double headerHeight;
  final double headerWidth;

  static GridMetrics of(Sheet sheet, double zoom) => GridMetrics(
        zoom: zoom,
        headerHeight: 24 * zoom,
        headerWidth: 46 * zoom,
      );

  double colWidth(Sheet sheet, int col) => sheet.colWidth(col) * zoom;

  double rowHeight(Sheet sheet, int row) => sheet.rowHeight(row) * zoom;

  double colLeft(Sheet sheet, int col) {
    var x = headerWidth;
    for (var c = 0; c < col; c++) {
      x += colWidth(sheet, c);
    }
    return x;
  }

  double rowTop(Sheet sheet, int row) {
    var y = headerHeight;
    for (var r = 0; r < row; r++) {
      y += rowHeight(sheet, r);
    }
    return y;
  }

  int colAt(Sheet sheet, double x) {
    var cursor = headerWidth;
    for (var c = 0; c < sheet.colCount; c++) {
      final w = colWidth(sheet, c);
      if (x >= cursor && x < cursor + w) return c;
      cursor += w;
    }
    return sheet.colCount - 1;
  }

  int rowAt(Sheet sheet, double y) {
    var cursor = headerHeight;
    for (var r = 0; r < sheet.rowCount; r++) {
      final h = rowHeight(sheet, r);
      if (y >= cursor && y < cursor + h) return r;
      cursor += h;
    }
    return sheet.rowCount - 1;
  }
}

class GridSelection {
  const GridSelection(this.col1, this.row1, this.col2, this.row2);

  final int col1;
  final int row1;
  final int col2;
  final int row2;

  int get minCol => math.min(col1, col2);
  int get maxCol => math.max(col1, col2);
  int get minRow => math.min(row1, row2);
  int get maxRow => math.max(row1, row2);
  int get colSpan => maxCol - minCol + 1;
  int get rowSpan => maxRow - minRow + 1;
  bool contains(int c, int r) => c >= minCol && c <= maxCol && r >= minRow && r <= maxRow;
  bool get isSingle => colSpan == 1 && rowSpan == 1;
}

/// Calc module controller: selection, scrolling metrics, cell editing and all
/// formatting commands exposed by the ribbon.
class SheetController extends ChangeNotifier {
  SheetController(this.workbook) {
    workbook.addListener(_onModelChanged);
  }

  final Workbook workbook;

  double _zoom = 1.0;
  double scrollX = 0;
  double scrollY = 0;
  Size viewport = const Size(800, 600);

  int activeCol = 0;
  int activeRow = 0;
  int anchorCol = 0;
  int anchorRow = 0;

  bool editing = false;
  String editSeed = '';
  int recalcCounter = 0;

  double get zoom => _zoom;

  Sheet get sheet => workbook.activeSheet;

  GridMetrics get metrics => GridMetrics.of(sheet, _zoom);

  GridSelection get selection => GridSelection(anchorCol, anchorRow, activeCol, activeRow);

  Cell get activeCell => sheet.cell(activeCol, activeRow);

  String get activeAddress => CellRef.encode(activeCol, activeRow);

  void refresh() {
    notifyListeners();
  }

  void _onModelChanged() {
    recalcCounter = workbook.recalcStamp;
    notifyListeners();
  }

  void setZoom(double value) {
    _zoom = value.clamp(0.4, 2.0);
    notifyListeners();
  }

  void setViewport(Size size) {
    viewport = size;
  }

  // ---------------------------------------------------------------------------
  // Navigation
  // ---------------------------------------------------------------------------

  void select(int col, int row, {bool extend = false}) {
    activeCol = col.clamp(0, sheet.colCount - 1) as int;
    activeRow = row.clamp(0, sheet.rowCount - 1) as int;
    if (!extend) {
      anchorCol = activeCol;
      anchorRow = activeRow;
    }
    editing = false;
    ensureVisible();
    notifyListeners();
  }

  void moveBy(int dc, int dr, {bool extend = false}) {
    select(activeCol + dc, activeRow + dr, extend: extend);
  }

  void selectAll() {
    // The anchor marks the far corner and the active cell stays at A1, which is
    // what the address box and the scroll position follow.
    anchorCol = sheet.colCount - 1;
    anchorRow = sheet.rowCount - 1;
    activeCol = 0;
    activeRow = 0;
    scrollX = 0;
    scrollY = 0;
    notifyListeners();
  }

  void selectColumn(int col) {
    anchorCol = col;
    activeCol = col;
    anchorRow = sheet.rowCount - 1;
    activeRow = 0;
    scrollY = 0;
    notifyListeners();
  }

  void selectRow(int row) {
    anchorRow = row;
    activeRow = row;
    anchorCol = sheet.colCount - 1;
    activeCol = 0;
    scrollX = 0;
    notifyListeners();
  }

  void scrollBy(double dx, double dy) {
    final metrics = this.metrics;
    final contentWidth = metrics.colLeft(sheet, sheet.colCount);
    final contentHeight = metrics.rowTop(sheet, sheet.rowCount);
    scrollX = (scrollX + dx).clamp(0.0, math.max(0.0, contentWidth - viewport.width));
    scrollY = (scrollY + dy).clamp(0.0, math.max(0.0, contentHeight - viewport.height));
    notifyListeners();
  }

  void ensureVisible() {
    final metrics = this.metrics;
    final left = metrics.colLeft(sheet, activeCol);
    final top = metrics.rowTop(sheet, activeRow);
    final right = left + metrics.colWidth(sheet, activeCol);
    final bottom = top + metrics.rowHeight(sheet, activeRow);
    final headerW = metrics.headerWidth;
    final headerH = metrics.headerHeight;
    if (left - headerW < scrollX) scrollX = math.max(0, left - headerW);
    if (right > scrollX + viewport.width) scrollX = right - viewport.width + 8;
    if (top - headerH < scrollY) scrollY = math.max(0, top - headerH);
    if (bottom > scrollY + viewport.height) scrollY = bottom - viewport.height + 8;
  }

  // ---------------------------------------------------------------------------
  // Editing
  // ---------------------------------------------------------------------------

  void beginEdit({String? seed}) {
    editSeed = seed ?? activeCell.text;
    editing = true;
    notifyListeners();
  }

  void cancelEdit() {
    editing = false;
    notifyListeners();
  }

  void commitEdit(String value, {bool moveDown = false}) {
    final cell = activeCell;
    final label = cell.text.isEmpty ? '输入' : '编辑';
    workbook.pushUndo(label);
    cell.text = value;
    editing = false;
    workbook.recalculateCell(sheet, cell);
    workbook.touch();
    if (moveDown) {
      moveBy(0, 1);
    } else {
      notifyListeners();
    }
  }

  void commitFromFormulaBar(String value) {
    final cell = activeCell;
    workbook.pushUndo(cell.text.isEmpty ? '输入' : '编辑');
    cell.text = value;
    workbook.recalculateCell(sheet, cell);
    workbook.touch();
  }

  void setCellText(int col, int row, String value, {String label = '输入'}) {
    workbook.pushUndo(label);
    final cell = sheet.cell(col, row);
    cell.text = value;
    workbook.recalculateCell(sheet, cell);
    workbook.touch();
  }

  // ---------------------------------------------------------------------------
  // Selection helpers
  // ---------------------------------------------------------------------------

  Iterable<Cell> get selectedCells sync* {
    final sel = selection;
    for (var r = sel.minRow; r <= sel.maxRow; r++) {
      for (var c = sel.minCol; c <= sel.maxCol; c++) {
        yield sheet.cell(c, r);
      }
    }
  }

  String get selectionSummary {
    if (selection.isSingle) {
      final cell = activeCell;
      if (cell.text.isEmpty) return '就绪';
      return cell.isFormula ? '公式：=${cell.formula}' : '值：${formatCellValue(cell)}';
    }
    final values = selectedCells.map((c) => c.value).toList();
    return summarizeSelection(values);
  }

  // ---------------------------------------------------------------------------
  // Formatting
  // ---------------------------------------------------------------------------

  void applyStyle(String label, CellStyle Function(CellStyle) transform) {
    workbook.pushUndo(label);
    final sel = selection;
    for (var r = sel.minRow; r <= sel.maxRow; r++) {
      for (var c = sel.minCol; c <= sel.maxCol; c++) {
        final cell = sheet.cell(c, r);
        cell.style = transform(cell.style);
      }
    }
    workbook.touch();
  }

  CellStyle get activeStyle => activeCell.style;

  void toggleBold() => applyStyle('加粗', (s) => s.copyWith(bold: !s.bold));
  void toggleItalic() => applyStyle('倾斜', (s) => s.copyWith(italic: !s.italic));
  void toggleUnderline() => applyStyle('下划线', (s) => s.copyWith(underline: !s.underline));
  void toggleStrike() => applyStyle('删除线', (s) => s.copyWith(strike: !s.strike));
  void toggleWrap() => applyStyle('自动换行', (s) => s.copyWith(wrap: !s.wrap));
  void setFontFamily(String family) => applyStyle('字体', (s) => s.copyWith(fontFamily: family));
  void setFontSize(double size) => applyStyle('字号', (s) => s.copyWith(fontSize: size));
  void setColor(int? color) => applyStyle('字体颜色', (s) => s.copyWith(color: color, clearColor: color == null));
  void setFill(int? color) => applyStyle('填充颜色', (s) => s.copyWith(fill: color, clearFill: color == null));
  void setAlign(int align) => applyStyle('对齐', (s) => s.copyWith(align: align));
  void setVerticalAlign(int align) => applyStyle('垂直对齐', (s) => s.copyWith(verticalAlign: align));
  void setNumFmt(int fmt) => applyStyle('数字格式', (s) => s.copyWith(numFmt: fmt));
  void setBorders(int flags) => applyStyle('边框', (s) => s.copyWith(borderFlags: flags));

  void mergeCells() {
    final sel = selection;
    if (sel.isSingle) return;
    workbook.pushUndo('合并单元格');
    sheet.addMerge(MergeRange(sel.minCol, sel.minRow, sel.maxCol, sel.maxRow));
    final anchor = sheet.cell(sel.minCol, sel.minRow);
    for (var r = sel.minRow; r <= sel.maxRow; r++) {
      for (var c = sel.minCol; c <= sel.maxCol; c++) {
        if (c == sel.minCol && r == sel.minRow) continue;
        final other = sheet.cellOrNull(c, r);
        if (other != null && other.text.isNotEmpty) {
          other.text = '';
          other.value = null;
        }
      }
    }
    anchor.style = anchor.style.copyWith(align: 1, verticalAlign: 0);
    workbook.touch();
  }

  void unmergeCells() {
    final sel = selection;
    workbook.pushUndo('取消合并');
    sheet.merges.removeWhere((m) => !(m.col2 < sel.minCol || m.col1 > sel.maxCol || m.row2 < sel.minRow || m.row1 > sel.maxRow));
    workbook.touch();
  }

  // ---------------------------------------------------------------------------
  // Structure edits
  // ---------------------------------------------------------------------------

  void insertRows({bool below = false}) {
    workbook.pushUndo('插入行');
    sheet.insertRows(activeRow + (below ? 1 : 0), selection.rowSpan);
    moveBy(0, below ? 1 : 0);
    workbook.recalculate();
    workbook.touch();
  }

  void deleteRows() {
    workbook.pushUndo('删除行');
    sheet.deleteRows(selection.minRow, selection.rowSpan);
    activeRow = math.min(activeRow, sheet.rowCount - 1);
    workbook.recalculate();
    workbook.touch();
  }

  void insertColumns({bool right = false}) {
    workbook.pushUndo('插入列');
    sheet.insertColumns(activeCol + (right ? 1 : 0), selection.colSpan);
    moveBy(right ? 1 : 0, 0);
    workbook.recalculate();
    workbook.touch();
  }

  void deleteColumns() {
    workbook.pushUndo('删除列');
    sheet.deleteColumns(selection.minCol, selection.colSpan);
    activeCol = math.min(activeCol, sheet.colCount - 1);
    workbook.recalculate();
    workbook.touch();
  }

  void clearContents() {
    workbook.pushUndo('清除内容');
    final sel = selection;
    for (var r = sel.minRow; r <= sel.maxRow; r++) {
      for (var c = sel.minCol; c <= sel.maxCol; c++) {
        final cell = sheet.cellOrNull(c, r);
        if (cell != null) {
          cell.text = '';
          cell.value = null;
        }
        sheet.removeCell(c, r);
      }
    }
    workbook.recalculate();
    workbook.touch();
  }

  void toggleFreeze() {
    workbook.pushUndo('冻结窗格');
    if (sheet.frozenRows == 0 && sheet.frozenCols == 0) {
      sheet.frozenRows = activeRow;
      sheet.frozenCols = activeCol;
    } else {
      sheet.frozenRows = 0;
      sheet.frozenCols = 0;
    }
    workbook.touch();
  }

  void setColumnWidth(int col, double width) {
    sheet.colWidths[col] = width.clamp(24, 600) as double;
    workbook.touch();
  }

  void setRowHeight(int row, double height) {
    sheet.rowHeights[row] = height.clamp(14, 400) as double;
    workbook.touch();
  }

  // ---------------------------------------------------------------------------
  // Clipboard
  // ---------------------------------------------------------------------------

  List<List<String>> _clipboard = <List<String>>[];

  Future<void> copySelection() async {
    final sel = selection;
    final rows = <List<String>>[];
    for (var r = sel.minRow; r <= sel.maxRow; r++) {
      final row = <String>[];
      for (var c = sel.minCol; c <= sel.maxCol; c++) {
        row.add(sheet.cell(c, r).text);
      }
      rows.add(row);
    }
    _clipboard = rows;
    final text = rows.map((r) => r.join('\t')).join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    notifyListeners();
  }

  Future<void> cutSelection() async {
    await copySelection();
    clearContents();
  }

  Future<void> paste() async {
    var rows = _clipboard;
    if (rows.isEmpty) {
      final data = await Clipboard.getData('text/plain');
      if (data?.text == null || data!.text!.isEmpty) return;
      rows = data.text!.split(RegExp(r'\r\n|\n|\r')).map((line) => line.split('\t')).toList();
    }
    if (rows.isEmpty) return;
    workbook.pushUndo('粘贴');
    for (var r = 0; r < rows.length; r++) {
      for (var c = 0; c < rows[r].length; c++) {
        final targetRow = activeRow + r;
        final targetCol = activeCol + c;
        if (targetRow >= sheet.rowCount || targetCol >= sheet.colCount) continue;
        final cell = sheet.cell(targetCol, targetRow);
        cell.text = rows[r][c];
      }
    }
    workbook.recalculate();
    workbook.touch();
    select(activeCol, activeRow);
  }

  /// Fills the selection with the value of the active cell (Ctrl+D).
  void fillDown() {
    workbook.pushUndo('向下填充');
    final sel = selection;
    final source = activeCell.text;
    for (var r = sel.minRow; r <= sel.maxRow; r++) {
      sheet.cell(activeCol, r).text = source;
    }
    workbook.recalculate();
    workbook.touch();
  }

  /// Sorts the selected rows by the active column.
  void sortSelection({bool ascending = true}) {
    final sel = selection;
    workbook.pushUndo(ascending ? '升序排序' : '降序排序');
    final keyCol = activeCol.clamp(sel.minCol, sel.maxCol) as int;
    var startRow = sel.minRow;
    final keyCell = sheet.cellOrNull(keyCol, startRow);
    final looksLikeHeader = keyCell != null &&
        keyCell.text.isNotEmpty &&
        num.tryParse(keyCell.text) == null &&
        sel.maxRow > sel.minRow;
    if (looksLikeHeader) startRow += 1;

    final rows = <List<String>>[];
    for (var r = startRow; r <= sel.maxRow; r++) {
      rows.add([for (var c = sel.minCol; c <= sel.maxCol; c++) sheet.cell(c, r).text]);
    }
    int compare(List<String> a, List<String> b) {
      final left = a[keyCol - sel.minCol];
      final right = b[keyCol - sel.minCol];
      final ln = num.tryParse(left);
      final rn = num.tryParse(right);
      if (ln != null && rn != null) return ascending ? ln.compareTo(rn) : rn.compareTo(ln);
      if (ln != null) return -1;
      if (rn != null) return 1;
      return ascending ? left.compareTo(right) : right.compareTo(left);
    }

    rows.sort(compare);
    for (var i = 0; i < rows.length; i++) {
      for (var c = 0; c < rows[i].length; c++) {
        sheet.cell(sel.minCol + c, startRow + i).text = rows[i][c];
      }
    }
    workbook.recalculate();
    workbook.touch();
  }

  // ---------------------------------------------------------------------------
  // Sheets
  // ---------------------------------------------------------------------------

  void addSheet() {
    workbook.pushUndo('插入工作表');
    workbook.addSheet();
  }

  void selectSheet(int index) {
    workbook.activeIndex = index;
    activeCol = 0;
    activeRow = 0;
    anchorCol = 0;
    anchorRow = 0;
    scrollX = 0;
    scrollY = 0;
    notifyListeners();
  }

  void renameSheet(int index, String name) {
    if (name.trim().isEmpty) return;
    workbook.pushUndo('重命名工作表');
    workbook.sheets[index].name = name.trim();
    workbook.recalculate();
    workbook.touch();
  }

  void deleteSheet(int index) {
    workbook.pushUndo('删除工作表');
    if (workbook.removeSheet(index)) {
      selectSheet(workbook.activeIndex);
    }
  }

  void undo() {
    workbook.undo();
    editing = false;
    notifyListeners();
  }

  void redo() {
    workbook.redo();
    editing = false;
    notifyListeners();
  }

  @override
  void dispose() {
    workbook.removeListener(_onModelChanged);
    super.dispose();
  }
}
