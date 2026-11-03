import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_state.dart';
import '../../app/theme.dart';
import '../../core/document.dart';
import '../../core/document_service.dart';
import '../../core/filter.dart';
import '../../model/slide/presentation.dart';
import '../../model/sheet/workbook.dart';
import '../../model/text/text_document.dart';
import '../common/keys.dart';
import '../common/ui_kit.dart';
import '../sheets/sheet_controller.dart';
import '../sheets/sheet_ribbon.dart';
import '../sheets/sheet_view.dart';
import '../slides/slides_controller.dart';
import '../slides/slides_ribbon.dart';
import '../slides/slides_view.dart';
import '../writer/writer_controller.dart';
import '../writer/writer_ribbon.dart';
import '../writer/writer_view.dart';
import 'backstage.dart';
import 'chrome.dart';
import 'file_dialogs.dart';
import 'ribbon_bar.dart';
import 'start_center.dart';

/// The application shell: window chrome, ribbon, document tabs and status bar,
/// plus the per-document module controllers.
class OfficeShell extends StatefulWidget {
  const OfficeShell({Key? key, required this.state}) : super(key: key);

  final AppState state;

  @override
  State<OfficeShell> createState() => _OfficeShellState();
}

class _OfficeShellState extends State<OfficeShell> {
  int _ribbonTab = 0;
  bool _collapsed = false;
  bool _backstage = false;

  final Map<String, WriterController> _writers = <String, WriterController>{};
  final Map<String, SheetController> _sheets = <String, SheetController>{};
  final Map<String, SlidesController> _slides = <String, SlidesController>{};

  /// Receives shortcuts (Ctrl+S/O/N...) even when no module widget has focus,
  /// e.g. on the start centre.
  final FocusNode _shellFocus = FocusNode(debugLabel: 'office-shell');

  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    state.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    _shellFocus.dispose();
    state.removeListener(_onStateChanged);
    for (final c in _writers.values) {
      c.dispose();
    }
    for (final c in _sheets.values) {
      c.dispose();
    }
    for (final c in _slides.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() {});
  }

  WriterController _writer(TextDocument doc) =>
      _writers.putIfAbsent(doc.id, () => WriterController(doc));

  SheetController _sheet(Workbook wb) => _sheets.putIfAbsent(wb.id, () => SheetController(wb));

  SlidesController _slidesFor(Presentation p) =>
      _slides.putIfAbsent(p.id, () => SlidesController(p));

  // ---------------------------------------------------------------------------
  // Commands
  // ---------------------------------------------------------------------------

  Future<void> _new(DocKind kind) async {
    switch (kind) {
      case DocKind.text:
        state.newTextDocument();
        break;
      case DocKind.sheet:
        state.newWorkbook();
        break;
      case DocKind.slide:
        state.newPresentation();
        break;
    }
    setState(() {
      _backstage = false;
      _ribbonTab = 0;
    });
  }

  Future<void> _openDialog() async {
    setState(() => _backstage = false);
    await showOpenDialog(context, state);
  }

  Future<void> _save({bool saveAs = false, String? presetFormatId}) async {
    final doc = state.activeDocument;
    if (doc == null) return;
    if (!saveAs && presetFormatId == null && doc.path != null && doc.formatId != null) {
      final filter = FilterRegistry.instance.byId(doc.formatId);
      if (filter != null && filter.format.canExport) {
        try {
          final bytes = await DocumentService.save(doc, filter.format);
          final path = await DocumentService.writeToPath(doc.path!, bytes);
          if (path == null) {
            state.showToast('写入文件失败，请检查目录权限', isError: true);
            return;
          }
          doc.markSaved();
          state.showToast('已保存 ${doc.fileBaseName}');
          state.rememberSaved(doc, doc.fileBaseName, bytes.length);
          return;
        } catch (e) {
          state.showToast('保存失败：$e', isError: true);
          return;
        }
      }
    }
    await showSaveDialog(context, state, doc, saveAs: saveAs || presetFormatId != null, presetFormatId: presetFormatId);
  }

  Future<void> _export(String formatId) async {
    final doc = state.activeDocument;
    if (doc == null) return;
    final filter = FilterRegistry.instance.byId(formatId);
    if (filter == null) return;
    final bytes = await DocumentService.save(doc, filter.format);
    final name = '${doc.title}.${filter.format.extension}';
    final path = await DocumentService.writeToPath(
      '${state.lastDirectory}/$name',
      bytes,
    );
    if (path == null) {
      DocumentService.download(name, bytes, filter.format.mime);
      state.showToast('已导出 $name');
    } else {
      state.showToast('已导出到 $path');
    }
    setState(() => _backstage = false);
  }

  Future<bool> _confirmClose(OfficeDocument doc) async {
    if (!doc.dirty) return true;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => FolioDialog(
        title: '是否保存更改？',
        subtitle: doc.title,
        icon: Icons.help_outline,
        width: 420,
        child: Text(
          '该文档包含尚未保存的修改，关闭前是否需要保存？',
          style: Wps.base(size: 12.5, color: Wps.textSecondary),
        ),
        actions: [
          SecondaryButton(label: '取消', onTap: () => Navigator.of(context).pop('cancel')),
          const SizedBox(width: 8),
          SecondaryButton(label: '不保存', onTap: () => Navigator.of(context).pop('discard')),
          const SizedBox(width: 8),
          PrimaryButton(label: '保存', onTap: () => Navigator.of(context).pop('save')),
        ],
      ),
    );
    if (result == null || result == 'cancel') return false;
    if (result == 'save') {
      await _save();
    }
    return true;
  }

  Future<void> _closeDocument(int index) async {
    final doc = state.documents[index];
    final ok = await _confirmClose(doc);
    if (!ok) return;
    _writers.remove(doc.id)?.dispose();
    _sheets.remove(doc.id)?.dispose();
    _slides.remove(doc.id)?.dispose();
    state.closeDocument(index);
    setState(() {});
    _shellFocus.requestFocus();
  }

  // ---------------------------------------------------------------------------
  // Keyboard
  // ---------------------------------------------------------------------------

  KeyEventResult _handleGlobalKey(FocusNode node, RawKeyEvent event) {
    if (event is! RawKeyDownEvent) return KeyEventResult.ignored;
    final ctrl = event.isControlPressed || event.isMetaPressed;
    if (!ctrl) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final shift = event.isShiftPressed;

    if (key == LogicalKeyboardKey.keyS) {
      _save(saveAs: shift);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyO) {
      _openDialog();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyN) {
      _new(DocKind.text);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyW) {
      if (state.activeIndex >= 0) _closeDocument(state.activeIndex);
      return KeyEventResult.handled;
    }

    final doc = state.activeDocument;
    if (doc is TextDocument) {
      final controller = _writer(doc);
      if (key == LogicalKeyboardKey.keyB) {
        controller.toggleBold();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyI) {
        controller.toggleItalic();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyU) {
        controller.toggleUnderline();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyZ) {
        shift ? controller.redo() : controller.undo();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyY) {
        controller.redo();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final doc = state.activeDocument;
    final tabs = _ribbonTabs(doc);
    final tabIndex = tabs.isEmpty ? 0 : math.min(_ribbonTab, tabs.length - 1);

    return Focus(
      focusNode: _shellFocus,
      autofocus: true,
      onKey: _handleGlobalKey,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: Column(
          children: [
            TitleBar(
              state: state,
              onSave: () => _save(),
              onUndo: _undo,
              onRedo: _redo,
              onOpenBackstage: () => setState(() => _backstage = !_backstage),
              onNew: _new,
            ),
            if (doc != null && !_backstage) ...[
              DocumentTabStrip(
                state: state,
                onActivate: (index) => setState(() {
                  state.activate(index);
                  _ribbonTab = 0;
                }),
                onClose: _closeDocument,
                onNewTab: () {
                  showMenu<String>(
                    context: context,
                    position: RelativeRect.fromLTRB(
                      MediaQuery.of(context).size.width - 240,
                      76,
                      220,
                      0,
                    ),
                    items: [
                      for (final kind in DocKind.values)
                        PopupMenuItem<String>(
                          value: kind.name,
                          height: 34,
                          child: Row(
                            children: [
                              Icon(iconForKind(kind), size: 15, color: colorForKind(kind)),
                              const SizedBox(width: 8),
                              Text('新建${kind.label}', style: Wps.base(size: 12.5)),
                            ],
                          ),
                        ),
                    ],
                  ).then((value) {
                    if (value == null) return;
                    final kind = DocKind.values.firstWhere((k) => k.name == value);
                    _new(kind);
                  });
                },
              ),
              RibbonBar(
                tabs: tabs,
                activeIndex: tabIndex,
                onTabChanged: (index) => setState(() => _ribbonTab = index),
                onFile: () => setState(() => _backstage = true),
                collapsed: _collapsed,
                onToggleCollapse: () => setState(() => _collapsed = !_collapsed),
              ),
            ],
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(child: _buildWorkspace(doc)),
                  if (_backstage)
                    Positioned.fill(
                      child: Backstage(
                        state: state,
                        onClose: () => setState(() => _backstage = false),
                        onNew: _new,
                        onOpen: _openDialog,
                        onSave: () => _save(),
                        onSaveAs: () => _save(saveAs: true),
                        onExport: _export,
                      ),
                    ),
                  if (state.toast != null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 24,
                      child: Center(
                        child: ToastBar(message: state.toast!, isError: state.toastIsError),
                      ),
                    ),
                ],
              ),
            ),
            if (doc != null && !_backstage) _statusBar(doc),
          ],
        ),
      ),
    );
  }

  Widget _buildWorkspace(OfficeDocument? doc) {
    if (doc == null) {
      return StartCenter(state: state, onNew: _new, onOpen: _openDialog);
    }
    if (doc is TextDocument) {
      return WriterView(controller: _writer(doc));
    }
    if (doc is Workbook) {
      return SheetView(controller: _sheet(doc));
    }
    if (doc is Presentation) {
      return SlidesView(controller: _slidesFor(doc));
    }
    return const SizedBox.shrink();
  }

  List<RibbonTabSpec> _ribbonTabs(OfficeDocument? doc) {
    if (doc is TextDocument) return writerRibbonTabs(_writer(doc));
    if (doc is Workbook) return sheetRibbonTabs(_sheet(doc));
    if (doc is Presentation) return slidesRibbonTabs(_slidesFor(doc));
    return const [];
  }

  void _undo() {
    final doc = state.activeDocument;
    if (doc is TextDocument) _writer(doc).undo();
    if (doc is Workbook) _sheet(doc).undo();
    if (doc is Presentation) _slidesFor(doc).undo();
  }

  void _redo() {
    final doc = state.activeDocument;
    if (doc is TextDocument) _writer(doc).redo();
    if (doc is Workbook) _sheet(doc).redo();
    if (doc is Presentation) _slidesFor(doc).redo();
  }

  Widget _statusBar(OfficeDocument doc) {
    if (doc is TextDocument) {
      final controller = _writer(doc);
      return AnimatedBuilder(
        animation: controller,
        builder: (context, _) => StatusBar(
          state: state,
          zoom: controller.zoom,
          onZoomChanged: controller.setZoom,
          leftExtra: Text(
            controller.activeBlock == null ? '未选择段落' : '当前样式：${controller.activeBlock!.type.label}',
            style: Wps.base(size: 11.5, color: Wps.textSecondary),
          ),
        ),
      );
    }
    if (doc is Workbook) {
      final controller = _sheet(doc);
      return AnimatedBuilder(
        animation: controller,
        builder: (context, _) => StatusBar(
          state: state,
          zoom: controller.zoom,
          onZoomChanged: controller.setZoom,
          leftExtra: Text(
            controller.selectionSummary,
            style: Wps.base(size: 11.5, color: Wps.textSecondary),
          ),
          rightExtra: Text(
            controller.activeAddress,
            style: Wps.base(size: 11.5, color: Wps.textSecondary),
          ),
        ),
      );
    }
    // Slides already report their position through the built-in page label.
    return StatusBar(
      state: state,
      zoom: 1.0,
      onZoomChanged: (_) {},
    );
  }
}
