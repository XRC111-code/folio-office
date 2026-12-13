import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import '../../model/sheet/workbook.dart';
import '../common/keys.dart';
import '../common/ui_kit.dart';
import 'sheet_controller.dart';
import 'sheet_painter.dart';

class SheetView extends StatefulWidget {
  const SheetView({Key? key, required this.controller}) : super(key: key);

  final SheetController controller;

  @override
  State<SheetView> createState() => _SheetViewState();
}

class _SheetViewState extends State<SheetView> {
  final FocusNode _gridFocus = FocusNode(debugLabel: 'sheet-grid');
  final TextEditingController _inlineEditor = TextEditingController();
  final FocusNode _inlineFocus = FocusNode(debugLabel: 'sheet-inline');

  String? _drag;
  int _resizeCol = 0;
  int _resizeRow = 0;
  double _resizeBase = 0;
  double _resizeStart = 0;
  DateTime _lastTap = DateTime.fromMillisecondsSinceEpoch(0);
  Offset _lastTapPos = Offset.zero;
  int _scrollDrag = 0; // 0 none, 1 vertical, 2 horizontal
  DateTime _enterHandledAt = DateTime.fromMillisecondsSinceEpoch(0);
  double _scrollDragStart = 0;
  double _scrollBase = 0;
  MouseCursor _cursor = SystemMouseCursors.basic;

  SheetController get controller => widget.controller;

  @override
  void dispose() {
    _gridFocus.dispose();
    _inlineEditor.dispose();
    _inlineFocus.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Coordinate helpers
  // ---------------------------------------------------------------------------

  double _colRight(int col) {
    final m = controller.metrics;
    return m.headerWidth +
        m.colLeft(controller.sheet, col) -
        m.headerWidth -
        controller.scrollX +
        m.colWidth(controller.sheet, col);
  }

  double _rowBottom(int row) {
    final m = controller.metrics;
    return m.headerHeight +
        m.rowTop(controller.sheet, row) -
        m.headerHeight -
        controller.scrollY +
        m.rowHeight(controller.sheet, row);
  }

  int _colAt(double x) {
    final m = controller.metrics;
    return m.colAt(controller.sheet, controller.scrollX + x);
  }

  int _rowAt(double y) {
    final m = controller.metrics;
    return m.rowAt(controller.sheet, controller.scrollY + y);
  }

  // ---------------------------------------------------------------------------
  // Pointer handling
  // ---------------------------------------------------------------------------

  void _onPointerDown(PointerDownEvent event) {
    _gridFocus.requestFocus();
    final m = controller.metrics;
    final pos = event.localPosition;
    final inHeader = pos.dy < m.headerHeight && pos.dx > m.headerWidth;
    final inRowHeader = pos.dx < m.headerWidth && pos.dy > m.headerHeight;
    final inCorner = pos.dx < m.headerWidth && pos.dy < m.headerHeight;

    // 右键：先落到被点的单元格（若在选区内则保留选区），再弹上下文菜单。
    if (event.buttons == kSecondaryButton) {
      if (!inHeader && !inRowHeader && !inCorner) {
        final col = _colAt(pos.dx);
        final row = _rowAt(pos.dy);
        if (!controller.selection.contains(col, row))
          controller.select(col, row);
        _showCellMenu(event.position);
      } else if (inHeader) {
        final col = _colAt(pos.dx);
        controller.selectColumn(col);
        _showColumnMenu(event.position);
      } else if (inRowHeader) {
        final row = _rowAt(pos.dy);
        controller.selectRow(row);
        _showRowMenu(event.position);
      }
      return;
    }

    if (event.buttons != kPrimaryButton) return;

    // Scrollbar dragging
    final size = context.size;
    if (size != null) {
      if (pos.dx > size.width - 12) {
        _scrollDrag = 1;
        _scrollDragStart = pos.dy;
        _scrollBase = controller.scrollY;
        return;
      }
      if (pos.dy > size.height - 12) {
        _scrollDrag = 2;
        _scrollDragStart = pos.dx;
        _scrollBase = controller.scrollX;
        return;
      }
    }

    if (inCorner) {
      controller.selectAll();
      return;
    }

    if (inHeader) {
      final col = _colAt(pos.dx);
      if ((_colRight(col) - pos.dx).abs() < 4 && pos.dx < _colRight(col) + 4) {
        _drag = 'colResize';
        _resizeCol = col;
        _resizeBase = controller.sheet.colWidth(col);
        _resizeStart = pos.dx;
        return;
      }
      controller.selectColumn(col);
      return;
    }

    if (inRowHeader) {
      final row = _rowAt(pos.dy);
      if ((_rowBottom(row) - pos.dy).abs() < 4) {
        _drag = 'rowResize';
        _resizeRow = row;
        _resizeBase = controller.sheet.rowHeight(row);
        _resizeStart = pos.dy;
        return;
      }
      controller.selectRow(row);
      return;
    }

    final col = _colAt(pos.dx);
    final row = _rowAt(pos.dy);
    final now = DateTime.now();
    final isDouble = now.difference(_lastTap).inMilliseconds < 320 &&
        (pos - _lastTapPos).distance < 6;
    _lastTap = now;
    _lastTapPos = pos;

    if (controller.editing) {
      _commitInlineEdit();
    }

    controller.select(col, row, extend: isShiftDown(event));
    _drag = 'select';

    if (isDouble) {
      _beginEdit();
    }
  }

  bool isShiftDown(PointerEvent event) => Keys.shift;

  void _onPointerMove(PointerMoveEvent event) {
    final pos = event.localPosition;
    if (_scrollDrag == 1) {
      final delta = pos.dy - _scrollDragStart;
      controller.scrollBy(0, delta * 4);
      _scrollDragStart = pos.dy;
      return;
    }
    if (_scrollDrag == 2) {
      final delta = pos.dx - _scrollDragStart;
      controller.scrollBy(delta * 4, 0);
      _scrollDragStart = pos.dx;
      return;
    }
    if (_drag == 'select' && event.buttons == kPrimaryButton) {
      final col = _colAt(pos.dx);
      final row = _rowAt(pos.dy);
      if (col != controller.activeCol || row != controller.activeRow) {
        controller.select(col, row, extend: true);
      }
      // Auto scroll when dragging past the edge
      if (pos.dy > (context.size?.height ?? 0) - 6) controller.scrollBy(0, 24);
      if (pos.dy < 0) controller.scrollBy(0, -24);
      return;
    }
    if (_drag == 'colResize') {
      final width = _resizeBase + (pos.dx - _resizeStart) / controller.zoom;
      controller.setColumnWidth(_resizeCol, width);
      return;
    }
    if (_drag == 'rowResize') {
      final height = _resizeBase + (pos.dy - _resizeStart) / controller.zoom;
      controller.setRowHeight(_resizeRow, height);
      return;
    }
  }

  void _onPointerUp(PointerEvent event) {
    // 拖拽结束时控制器不会再发通知，这里主动重建一次，
    // 好让选区工具条从“拖拽中隐藏”恢复显示。
    setState(() {
      _drag = null;
      _scrollDrag = 0;
    });
  }

  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (Keys.shift) {
      controller.scrollBy(event.scrollDelta.dy + event.scrollDelta.dx, 0);
    } else {
      controller.scrollBy(event.scrollDelta.dx, event.scrollDelta.dy);
    }
  }

  void _onHover(PointerHoverEvent event) {
    final m = controller.metrics;
    final pos = event.localPosition;
    MouseCursor cursor = SystemMouseCursors.basic;
    if (pos.dy < m.headerHeight && pos.dx > m.headerWidth) {
      final col = _colAt(pos.dx);
      cursor = (_colRight(col) - pos.dx).abs() < 4
          ? SystemMouseCursors.resizeColumn
          : SystemMouseCursors.basic;
    } else if (pos.dx < m.headerWidth && pos.dy > m.headerHeight) {
      final row = _rowAt(pos.dy);
      cursor = (_rowBottom(row) - pos.dy).abs() < 4
          ? SystemMouseCursors.resizeRow
          : SystemMouseCursors.basic;
    } else if (pos.dx > m.headerWidth && pos.dy > m.headerHeight) {
      cursor = SystemMouseCursors.text;
    }
    if (cursor != _cursor) setState(() => _cursor = cursor);
  }

  // ---------------------------------------------------------------------------
  // Editing
  // ---------------------------------------------------------------------------

  void _beginEdit({String? seed}) {
    final cell = controller.activeCell;
    controller.beginEdit(seed: seed ?? cell.text);
    _inlineEditor.value = TextEditingValue(
      text: seed ?? cell.text,
      selection: TextSelection.collapsed(offset: (seed ?? cell.text).length),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _inlineFocus.requestFocus();
    });
  }

  void _commitInlineEdit({bool moveDown = false}) {
    if (!controller.editing) return;
    if (moveDown) _enterHandledAt = DateTime.now();
    final text = _inlineEditor.text;
    controller.commitEdit(text, moveDown: moveDown);
    _gridFocus.requestFocus();
  }

  void _cancelInlineEdit() {
    controller.cancelEdit();
    _gridFocus.requestFocus();
  }

  KeyEventResult _onKey(FocusNode node, RawKeyEvent event) {
    if (event is! RawKeyDownEvent) return KeyEventResult.ignored;
    final ctrl = event.isControlPressed || event.isMetaPressed;
    final shift = event.isShiftPressed;
    final key = event.logicalKey;

    if (controller.editing) {
      if (key == LogicalKeyboardKey.escape) {
        _cancelInlineEdit();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter) {
        // Enter may arrive twice (framework action + raw key); the commit
        // itself is idempotent because it clears `editing`.
        _commitInlineEdit(moveDown: true);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.tab) {
        _commitInlineEdit();
        controller.moveBy(shift ? -1 : 1, 0);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (ctrl && key == LogicalKeyboardKey.keyS) return KeyEventResult.ignored;

    if (key == LogicalKeyboardKey.arrowUp) {
      controller.moveBy(0, -1, extend: shift);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      controller.moveBy(0, 1, extend: shift);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      controller.moveBy(-1, 0, extend: shift);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      controller.moveBy(1, 0, extend: shift);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.tab) {
      controller.moveBy(shift ? -1 : 1, 0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      // The same physical Enter can be dispatched twice: once to the inline
      // editor (which commits and moves down) and once to the grid that just
      // regained focus. Ignore the echo so the selection advances only once.
      if (DateTime.now().difference(_enterHandledAt).inMilliseconds < 180) {
        return KeyEventResult.handled;
      }
      _enterHandledAt = DateTime.now();
      controller.moveBy(0, shift ? -1 : 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      controller.clearContents();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f2) {
      _beginEdit();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      controller.select(0, ctrl ? 0 : controller.activeRow);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      controller.select(controller.sheet.colCount - 1, controller.activeRow);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageDown) {
      controller.moveBy(0, 20, extend: shift);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageUp) {
      controller.moveBy(0, -20, extend: shift);
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.keyA) {
      controller.selectAll();
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.keyC) {
      controller.copySelection();
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.keyX) {
      controller.cutSelection();
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.keyV) {
      controller.paste();
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.keyB) {
      controller.toggleBold();
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.keyI) {
      controller.toggleItalic();
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.keyU) {
      controller.toggleUnderline();
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.keyZ) {
      shift ? controller.redo() : controller.undo();
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.keyY) {
      controller.redo();
      return KeyEventResult.handled;
    }
    if (ctrl && key == LogicalKeyboardKey.keyD) {
      controller.fillDown();
      return KeyEventResult.handled;
    }

    final character = event.character;
    if (!ctrl &&
        character != null &&
        character.length == 1 &&
        character.codeUnitAt(0) >= 32) {
      _beginEdit(seed: character);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ---------------------------------------------------------------------------
  // Context menus —— 参照 Univer 的右键菜单：剪贴板 / 结构编辑 / 合并 / 视图
  // ---------------------------------------------------------------------------

  PopupMenuItem<String> _menuItem(
    String value,
    IconData icon,
    String label, {
    String? shortcut,
    bool enabled = true,
  }) {
    return PopupMenuItem<String>(
      value: value,
      height: 32,
      enabled: enabled,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Icon(icon,
              size: 14, color: enabled ? Wps.textSecondary : Wps.textTertiary),
          const SizedBox(width: 10),
          Text(label,
              style: Wps.base(
                  size: 12.5, color: enabled ? Wps.text : Wps.textTertiary)),
          const Spacer(),
          if (shortcut != null) ...[
            const SizedBox(width: 18),
            Text(shortcut, style: Wps.base(size: 11, color: Wps.textTertiary)),
          ],
        ],
      ),
    );
  }

  Future<String?> _menu(Offset position, List<PopupMenuEntry<String>> items) {
    final overlay = Overlay.of(context, rootOverlay: true)!
        .context
        .findRenderObject() as RenderBox;
    return showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
          position & const Size(1, 1), Offset.zero & overlay.size),
      constraints: const BoxConstraints(minWidth: 210),
      items: items,
    );
  }

  Future<void> _showCellMenu(Offset position) async {
    final merged =
        controller.sheet.mergeAt(controller.activeCol, controller.activeRow) !=
            null;
    final frozen =
        controller.sheet.frozenRows > 0 || controller.sheet.frozenCols > 0;
    final hasRange = !controller.selection.isSingle;
    final result = await _menu(position, <PopupMenuEntry<String>>[
      _menuItem('cut', Icons.content_cut, '剪切', shortcut: 'Ctrl+X'),
      _menuItem('copy', Icons.content_copy, '复制', shortcut: 'Ctrl+C'),
      _menuItem('paste', Icons.content_paste, '粘贴', shortcut: 'Ctrl+V'),
      const PopupMenuDivider(height: 8),
      _menuItem('insertRowAbove', Icons.vertical_align_top, '在上方插入行'),
      _menuItem('insertRowBelow', Icons.vertical_align_bottom, '在下方插入行'),
      _menuItem('insertColLeft', Icons.keyboard_tab, '在左侧插入列'),
      _menuItem('insertColRight', Icons.keyboard_tab, '在右侧插入列'),
      _menuItem('deleteRow', Icons.playlist_remove, '删除行'),
      _menuItem('deleteCol', Icons.playlist_remove, '删除列'),
      const PopupMenuDivider(height: 8),
      _menuItem('merge', Icons.merge_type, merged ? '取消合并' : '合并单元格',
          enabled: merged || hasRange),
      _menuItem('fill', Icons.format_color_fill, '填充颜色…'),
      _menuItem('clearFormat', Icons.format_clear, '清除格式'),
      _menuItem('clear', Icons.backspace_outlined, '清除内容', shortcut: 'Delete'),
    ]);
    if (result == null) return;
    if (!mounted) return;
    switch (result) {
      case 'cut':
        controller.cutSelection();
        break;
      case 'copy':
        controller.copySelection();
        break;
      case 'paste':
        controller.paste();
        break;
      case 'insertRowAbove':
        controller.insertRows();
        break;
      case 'insertRowBelow':
        controller.insertRows(below: true);
        break;
      case 'insertColLeft':
        controller.insertColumns();
        break;
      case 'insertColRight':
        controller.insertColumns(right: true);
        break;
      case 'deleteRow':
        controller.deleteRows();
        break;
      case 'deleteCol':
        controller.deleteColumns();
        break;
      case 'merge':
        merged ? controller.unmergeCells() : controller.mergeCells();
        break;
      case 'fill':
        final picked = await showColorDialog(
            context, controller.activeCell.style.fill,
            title: '填充颜色');
        if (picked != null) controller.setFill(picked.color);
        break;
      case 'clearFormat':
        controller.applyStyle('清除格式', (_) => const CellStyle());
        break;
      case 'clear':
        controller.clearContents();
        break;
    }
    _gridFocus.requestFocus();
  }

  Future<void> _showColumnMenu(Offset position) async {
    final frozen =
        controller.sheet.frozenCols > 0 || controller.sheet.frozenRows > 0;
    final result = await _menu(position, <PopupMenuEntry<String>>[
      _menuItem('insertLeft', Icons.keyboard_tab, '在左侧插入列'),
      _menuItem('insertRight', Icons.keyboard_tab, '在右侧插入列'),
      _menuItem('delete', Icons.playlist_remove, '删除列'),
      const PopupMenuDivider(height: 8),
      _menuItem('freeze', Icons.ac_unit, frozen ? '取消冻结窗格' : '冻结到此列'),
      _menuItem('sortAsc', Icons.arrow_upward, '按此列升序'),
      _menuItem('sortDesc', Icons.arrow_downward, '按此列降序'),
    ]);
    if (result == null) return;
    switch (result) {
      case 'insertLeft':
        controller.insertColumns();
        break;
      case 'insertRight':
        controller.insertColumns(right: true);
        break;
      case 'delete':
        controller.deleteColumns();
        break;
      case 'freeze':
        controller.toggleFreeze();
        break;
      case 'sortAsc':
        controller.sortSelection(ascending: true);
        break;
      case 'sortDesc':
        controller.sortSelection(ascending: false);
        break;
    }
    _gridFocus.requestFocus();
  }

  Future<void> _showRowMenu(Offset position) async {
    final frozen =
        controller.sheet.frozenRows > 0 || controller.sheet.frozenCols > 0;
    final result = await _menu(position, <PopupMenuEntry<String>>[
      _menuItem('insertAbove', Icons.vertical_align_top, '在上方插入行'),
      _menuItem('insertBelow', Icons.vertical_align_bottom, '在下方插入行'),
      _menuItem('delete', Icons.playlist_remove, '删除行'),
      const PopupMenuDivider(height: 8),
      _menuItem('freeze', Icons.ac_unit, frozen ? '取消冻结窗格' : '冻结到此行'),
      _menuItem('sortAsc', Icons.arrow_upward, '升序排列'),
      _menuItem('sortDesc', Icons.arrow_downward, '降序排列'),
    ]);
    if (result == null) return;
    switch (result) {
      case 'insertAbove':
        controller.insertRows();
        break;
      case 'insertBelow':
        controller.insertRows(below: true);
        break;
      case 'delete':
        controller.deleteRows();
        break;
      case 'freeze':
        controller.toggleFreeze();
        break;
      case 'sortAsc':
        controller.sortSelection(ascending: true);
        break;
      case 'sortDesc':
        controller.sortSelection(ascending: false);
        break;
    }
    _gridFocus.requestFocus();
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return Column(
          children: [
            _FormulaBar(controller: controller),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  controller.setViewport(
                      Size(constraints.maxWidth, constraints.maxHeight));
                  return MouseRegion(
                    cursor: _cursor,
                    onHover: _onHover,
                    child: Focus(
                      focusNode: _gridFocus,
                      onKey: _onKey,
                      child: Listener(
                        onPointerDown: _onPointerDown,
                        onPointerMove: _onPointerMove,
                        onPointerUp: _onPointerUp,
                        onPointerSignal: _onSignal,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: CustomPaint(
                                painter: SheetGridPainter(
                                    controller: controller,
                                    showGridlines: true),
                              ),
                            ),
                            if (controller.editing)
                              _inlineEditorOverlay(constraints),
                            if (!controller.editing &&
                                !controller.selection.isSingle &&
                                _drag == null)
                              _selectionToolbar(constraints),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            _SheetTabBar(controller: controller),
          ],
        );
      },
    );
  }

  /// 选中多格时浮在选区上方的快捷工具条，参照 Univer 的选区工具条：
  /// 只放最高频的几项，完整能力仍在功能区里。
  Widget _selectionToolbar(BoxConstraints viewport) {
    final metrics = controller.metrics;
    final sheet = controller.sheet;
    final sel = controller.selection;
    final style = controller.activeCell.style;
    final merged =
        sheet.mergeAt(controller.activeCol, controller.activeRow) != null;

    final left = metrics.colLeft(sheet, sel.minCol) - controller.scrollX;
    final top = metrics.rowTop(sheet, sel.minRow) - controller.scrollY;
    final bottom = metrics.rowTop(sheet, sel.maxRow) -
        controller.scrollY +
        metrics.rowHeight(sheet, sel.maxRow);

    const barWidth = 226.0;
    const barHeight = 32.0;
    const gap = 6.0;
    final maxX = math.max(gap, viewport.maxWidth - barWidth - gap);
    final x = left.clamp(gap, maxX).toDouble();
    // 优先浮在选区上方；上方被表头挡住时改到选区下方，避免盖住列标。
    var y = top - barHeight - gap;
    if (y < metrics.headerHeight + gap) {
      y = math.min(bottom + gap, viewport.maxHeight - barHeight - gap);
    }

    return Positioned(
      left: x,
      top: y,
      width: barWidth,
      height: barHeight,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: Wps.borderStrong),
          boxShadow: const [
            BoxShadow(
                color: Color(0x1F000000), blurRadius: 8, offset: Offset(0, 2)),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _QuickBarButton(
              tooltip: '加粗 (Ctrl+B)',
              active: style.bold,
              onTap: controller.toggleBold,
              child: Text('B',
                  style: Wps.base(size: 12.5, weight: FontWeight.w800)),
            ),
            _QuickBarButton(
              tooltip: '倾斜 (Ctrl+I)',
              active: style.italic,
              onTap: controller.toggleItalic,
              child: Text('I',
                  style: Wps.base(size: 12.5, weight: FontWeight.w600)
                      .copyWith(fontStyle: FontStyle.italic)),
            ),
            _QuickBarButton(
              tooltip: '下划线 (Ctrl+U)',
              active: style.underline,
              onTap: controller.toggleUnderline,
              child: Text('U',
                  style: Wps.base(size: 12.5, weight: FontWeight.w600)
                      .copyWith(decoration: TextDecoration.underline)),
            ),
            Container(width: 1, height: 16, color: Wps.border),
            _QuickBarButton(
              tooltip: '填充颜色',
              onTap: _pickFillColor,
              child: const Icon(Icons.format_color_fill, size: 14),
            ),
            _QuickBarButton(
              tooltip: merged ? '取消合并' : '合并单元格',
              active: merged,
              onTap: _toggleMerge,
              child:
                  Icon(merged ? Icons.call_split : Icons.merge_type, size: 14),
            ),
            _QuickBarButton(
              tooltip: '清除格式',
              onTap: () =>
                  controller.applyStyle('清除格式', (_) => const CellStyle()),
              child: const Icon(Icons.format_clear, size: 14),
            ),
            _QuickBarButton(
              tooltip: '复制 (Ctrl+C)',
              onTap: controller.copySelection,
              child: const Icon(Icons.content_copy, size: 13),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickFillColor() async {
    final picked = await showColorDialog(
        context, controller.activeCell.style.fill,
        title: '填充颜色');
    if (picked != null) controller.setFill(picked.color);
    _gridFocus.requestFocus();
  }

  void _toggleMerge() {
    final merged =
        controller.sheet.mergeAt(controller.activeCol, controller.activeRow) !=
            null;
    merged ? controller.unmergeCells() : controller.mergeCells();
    _gridFocus.requestFocus();
  }

  Widget _inlineEditorOverlay(BoxConstraints constraints) {
    final m = controller.metrics;
    final left = m.headerWidth +
        m.colLeft(controller.sheet, controller.activeCol) -
        m.headerWidth -
        controller.scrollX;
    final top = m.headerHeight +
        m.rowTop(controller.sheet, controller.activeRow) -
        m.headerHeight -
        controller.scrollY;
    final width =
        math.max(60.0, m.colWidth(controller.sheet, controller.activeCol));
    final height =
        math.max(22.0, m.rowHeight(controller.sheet, controller.activeRow));
    final style = controller.activeCell.style;
    return Positioned(
      left: left,
      top: top,
      width: width,
      height: height,
      child: Material(
        color: Colors.white,
        elevation: 3,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration:
              BoxDecoration(border: Border.all(color: Wps.primary, width: 1.6)),
          alignment: Alignment.centerLeft,
          child: TextField(
            controller: _inlineEditor,
            focusNode: _inlineFocus,
            autofocus: true,
            style: Wps.base(
              size: (style.fontSize ?? 11) * controller.zoom,
              weight: style.bold ? FontWeight.w600 : FontWeight.w400,
            ),
            decoration: const InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.zero,
            ),
            onSubmitted: (_) => _commitInlineEdit(moveDown: true),
          ),
        ),
      ),
    );
  }
}

class _FormulaBar extends StatefulWidget {
  const _FormulaBar({required this.controller});

  final SheetController controller;

  @override
  State<_FormulaBar> createState() => _FormulaBarState();
}

class _FormulaBarState extends State<_FormulaBar> {
  final TextEditingController _address = TextEditingController(text: 'A1');
  final TextEditingController _formula = TextEditingController();
  final FocusNode _formulaFocus = FocusNode();
  late final VoidCallback _listener;

  @override
  void initState() {
    super.initState();
    _listener = _sync;
    widget.controller.addListener(_listener);
    _sync();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_listener);
    _address.dispose();
    _formula.dispose();
    _formulaFocus.dispose();
    super.dispose();
  }

  void _sync() {
    if (!mounted) return;
    final address = widget.controller.activeAddress;
    if (_address.text != address) _address.text = address;
    final cell = widget.controller.activeCell;
    if (!_formulaFocus.hasFocus && _formula.text != cell.text) {
      _formula.value = TextEditingValue(
        text: cell.text,
        selection: TextSelection.collapsed(offset: cell.text.length),
      );
    }
  }

  void _goToAddress(String value) {
    final decoded = CellRef.decode(value);
    if (decoded == null) {
      _sync();
      return;
    }
    widget.controller.select(decoded[0], decoded[1]);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 30,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Wps.border)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 6),
          Container(
            width: 84,
            height: 24,
            decoration: BoxDecoration(
              border: Border.all(color: Wps.borderStrong),
              borderRadius: BorderRadius.circular(3),
            ),
            alignment: Alignment.center,
            child: TextField(
              controller: _address,
              style: Wps.base(size: 12),
              textAlign: TextAlign.center,
              decoration: const InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.zero,
              ),
              onSubmitted: _goToAddress,
            ),
          ),
          const SizedBox(width: 4),
          PopupMenuButton<String>(
            tooltip: '插入函数',
            onSelected: (name) {
              _formula.text = '=$name(';
              _formula.selection =
                  TextSelection.collapsed(offset: _formula.text.length);
              _formulaFocus.requestFocus();
            },
            itemBuilder: (context) => _commonFunctions
                .map((f) => PopupMenuItem<String>(
                      value: f,
                      height: 30,
                      child: Text('$f   ', style: Wps.base(size: 12)),
                    ))
                .toList(),
            child: Container(
              width: 52,
              height: 24,
              alignment: Alignment.center,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('fx',
                      style: Wps.base(
                          size: 12,
                          color: Wps.textSecondary,
                          weight: FontWeight.w600)),
                  const Icon(Icons.arrow_drop_down,
                      size: 14, color: Wps.textTertiary),
                ],
              ),
            ),
          ),
          Container(width: 1, height: 16, color: Wps.border),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              controller: _formula,
              focusNode: _formulaFocus,
              style: Wps.base(size: 12.5),
              decoration: const InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: '输入内容或公式，例如 =SUM(B2:E2)',
                hintStyle: TextStyle(color: Wps.textTertiary, fontSize: 12),
              ),
              onSubmitted: (value) {
                widget.controller.commitFromFormulaBar(value);
                _formulaFocus.unfocus();
                widget.controller.refresh();
              },
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }
}

const List<String> _commonFunctions = <String>[
  'SUM',
  'AVERAGE',
  'COUNT',
  'MAX',
  'MIN',
  'IF',
  'ROUND',
  'SUMIF',
  'COUNTIF',
  'VLOOKUP',
  'CONCATENATE',
  'TODAY',
];

class _SheetTabBar extends StatelessWidget {
  const _SheetTabBar({required this.controller});

  final SheetController controller;

  @override
  Widget build(BuildContext context) {
    final workbook = controller.workbook;
    return Container(
      height: 30,
      decoration: const BoxDecoration(
        color: Color(0xFFF7F8FA),
        border: Border(top: BorderSide(color: Wps.border)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 4),
          IconButton(
            tooltip: '添加工作表',
            icon: const Icon(Icons.add, size: 15),
            splashRadius: 12,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            onPressed: controller.addSheet,
          ),
          const VerticalDivider(width: 8, indent: 6, endIndent: 6),
          Expanded(
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: workbook.sheets.length,
              itemBuilder: (context, index) {
                final sheet = workbook.sheets[index];
                final active = index == workbook.activeIndex;
                return GestureDetector(
                  onTap: () => controller.selectSheet(index),
                  onDoubleTap: () => _renameDialog(context, index),
                  onSecondaryTapDown: (details) =>
                      _showContextMenu(context, details.globalPosition, index),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    margin: const EdgeInsets.only(right: 2, top: 2),
                    decoration: BoxDecoration(
                      color: active ? Colors.white : Colors.transparent,
                      border: Border(
                        top: BorderSide(
                            color: active
                                ? Color(sheet.tabColor)
                                : Colors.transparent,
                            width: 2),
                        left: const BorderSide(color: Wps.border),
                        right: const BorderSide(color: Wps.border),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      sheet.name,
                      style: Wps.base(
                        size: 12,
                        color: active ? Wps.primary : Wps.textSecondary,
                        weight: active ? FontWeight.w600 : FontWeight.w400,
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
  }

  void _showContextMenu(
      BuildContext context, Offset position, int index) async {
    final overlay = Overlay.of(context, rootOverlay: true)!
        .context
        .findRenderObject() as RenderBox;
    final result = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
          position & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        PopupMenuItem<String>(
            value: 'rename',
            height: 32,
            child: Text('重命名', style: Wps.base(size: 12.5))),
        PopupMenuItem<String>(
            value: 'delete',
            height: 32,
            child: Text('删除工作表', style: Wps.base(size: 12.5))),
      ],
    );
    if (result == 'rename') {
      _renameDialog(context, index);
    } else if (result == 'delete') {
      controller.deleteSheet(index);
    }
  }

  void _renameDialog(BuildContext context, int index) {
    final editing =
        TextEditingController(text: controller.workbook.sheets[index].name);
    showDialog<void>(
      context: context,
      builder: (context) => FolioDialog(
        title: '重命名工作表',
        width: 340,
        child: TextField(
          controller: editing,
          autofocus: true,
          style: Wps.base(size: 13),
          decoration: const InputDecoration(
              isDense: true, border: OutlineInputBorder()),
        ),
        actions: [
          SecondaryButton(
              label: '取消', onTap: () => Navigator.of(context).pop()),
          const SizedBox(width: 8),
          PrimaryButton(
            label: '确定',
            onTap: () {
              controller.renameSheet(index, editing.text);
              Navigator.of(context).pop();
            },
          ),
        ],
      ),
    );
  }
}

/// 选区工具条上的一枚小按钮：悬停高亮、可显示选中态。
class _QuickBarButton extends StatefulWidget {
  const _QuickBarButton({
    required this.tooltip,
    required this.child,
    required this.onTap,
    this.active = false,
  });

  final String tooltip;
  final Widget child;
  final VoidCallback onTap;
  final bool active;

  @override
  State<_QuickBarButton> createState() => _QuickBarButtonState();
}

class _QuickBarButtonState extends State<_QuickBarButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final background = widget.active
        ? Wps.primarySoft
        : _hover
            ? Wps.ribbonHover
            : Colors.transparent;
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            width: 26,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(3),
            ),
            child: IconTheme(
              data:
                  IconThemeData(color: widget.active ? Wps.primary : Wps.text),
              child: DefaultTextStyle(
                style: Wps.base(
                    size: 12.5, color: widget.active ? Wps.primary : Wps.text),
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
