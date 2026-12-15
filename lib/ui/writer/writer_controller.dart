import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import '../../core/units.dart';
import '../../model/text/text_document.dart';

/// Default character size of each block type, in points (chinese type sizes:
/// 二号 / 三号 / 四号 / 五号).
double blockTypeFontSize(BlockType type) {
  switch (type) {
    case BlockType.heading1:
      return 22;
    case BlockType.heading2:
      return 16;
    case BlockType.heading3:
      return 14;
    default:
      return 10.5;
  }
}

/// Effective font size of a block in logical pixels, so the model can keep
/// point sizes (as OOXML does) while the layout works in device independent
/// pixels.
double blockFontPx(ParagraphBlock block, {double zoom = 1}) =>
    Units.ptToPx(block.base.fontSize ?? blockTypeFontSize(block.type)) * zoom;

TextStyle charTextStyle(
  CharFormat fmt,
  TextDocument document,
  BlockType type, {
  double zoom = 1,
  Color fallbackColor = Wps.text,
  double lineHeight = 1.5,
}) {
  final size = Units.ptToPx(fmt.fontSize ?? blockTypeFontSize(type)) * zoom;
  final decorations = <TextDecoration>[];
  if (fmt.underline) decorations.add(TextDecoration.underline);
  if (fmt.strike) decorations.add(TextDecoration.lineThrough);
  return TextStyle(
    fontFamily: fmt.fontFamily ?? (type.isHeading ? '微软雅黑' : document.defaultFont),
    fontFamilyFallback: const <String>[
      'Microsoft YaHei',
      'PingFang SC',
      'Noto Sans SC',
      'Noto Sans CJK SC',
      'Source Han Sans SC',
      'WenQuanYi Micro Hei',
      'sans-serif',
    ],
    fontSize: size,
    height: lineHeight,
    color: fmt.color == null ? fallbackColor : Color(fmt.color!),
    fontWeight: (fmt.bold || type.isHeading) ? FontWeight.w700 : FontWeight.w400,
    fontStyle: fmt.italic ? FontStyle.italic : FontStyle.normal,
    decoration: decorations.isEmpty ? TextDecoration.none : TextDecoration.combine(decorations),
    decorationColor: fmt.color == null ? fallbackColor : Color(fmt.color!),
    backgroundColor: fmt.highlight == null ? null : Color(fmt.highlight!),
  );
}

/// Builds the rich text span of a paragraph. Used by both the layout engine and
/// the editable field so pagination and editing agree on metrics.
TextSpan buildParagraphSpan(
  ParagraphBlock block,
  TextDocument document, {
  double zoom = 1,
  Color fallbackColor = Wps.text,
}) {
  final base = charTextStyle(
    block.base,
    document,
    block.type,
    zoom: zoom,
    fallbackColor: fallbackColor,
    lineHeight: block.lineHeight,
  );
  final runs = densifyRuns(block);
  if (runs.isEmpty) return TextSpan(style: base, text: '');
  final children = <TextSpan>[];
  for (final run in runs) {
    final text = block.text.substring(run.start.clamp(0, block.text.length) as int,
        run.end.clamp(0, block.text.length) as int);
    children.add(TextSpan(
      text: text,
      style: charTextStyle(
        run.format,
        document,
        block.type,
        zoom: zoom,
        fallbackColor: fallbackColor,
        lineHeight: block.lineHeight,
      ),
    ));
  }
  return TextSpan(style: base, children: children);
}

/// Adds the visual first-line indent (in full-width characters) used by Word
/// paragraphs. The model keeps the indent separately from the text; the span
/// prepends ideographic spaces so layout and the read-only renderer agree.
TextSpan paragraphDisplaySpan(
  ParagraphBlock block,
  TextDocument document, {
  double zoom = 1,
  Color fallbackColor = Wps.text,
}) {
  final span = buildParagraphSpan(block, document, zoom: zoom, fallbackColor: fallbackColor);
  final sizePt = block.base.fontSize ?? blockTypeFontSize(block.type);
  final chars = (block.firstLineIndentPt > 0 && sizePt > 0)
      ? (block.firstLineIndentPt / sizePt).round()
      : 0;
  if (chars <= 0) return span;
  return TextSpan(style: span.style, children: <InlineSpan>[
    TextSpan(text: '\u3000' * chars, style: span.style),
    span,
  ]);
}

/// Text editing controller that keeps the paragraph's style runs in sync while
/// the user types, and renders the paragraph with per-run formatting.
class RichTextController extends TextEditingController {
  RichTextController({
    required this.block,
    required this.document,
    required this.zoom,
    required this.onBeforeEdit,
    required this.onChanged,
    required this.onParagraphBreak,
  }) : super(text: block.text);

  ParagraphBlock block;
  final TextDocument document;
  /// Called *before* the model is mutated, so the writer can capture the undo
  /// anchor while the document still holds the previous text.
  final VoidCallback onBeforeEdit;

  /// Called after the paragraph text has changed.
  final VoidCallback onChanged;

  /// Called when the user presses Enter: the controller has already trimmed the
  /// paragraph and hands the trailing text to the writer, which creates the new
  /// paragraph. The newline itself never reaches the model.
  final void Function(String tail) onParagraphBreak;

  double zoom;

  @override
  set value(TextEditingValue newValue) {
    if (newValue.text != text) {
      final breakIndex = newValue.text.indexOf('\n');
      if (breakIndex >= 0) {
        // Refuse the newline: the paragraph is split instead, which keeps the
        // document model free of hard line breaks inside a paragraph.
        final without = newValue.text.replaceFirst('\n', '');
        final caret = breakIndex.clamp(0, without.length) as int;
        onBeforeEdit();
        block.text = without.substring(0, caret);
        block.normalize();
        onParagraphBreak(without.substring(caret));
        super.value = TextEditingValue(
          text: block.text,
          selection: TextSelection.collapsed(offset: caret),
        );
        return;
      }
      onBeforeEdit();
      _remapRuns(text, newValue.text);
      block.text = newValue.text;
      onChanged();
    }
    super.value = newValue;
  }

  /// Points this controller at a restored model instance (used after
  /// undo/redo, which replace the block objects) without editing the document.
  void rebind(ParagraphBlock next) {
    if (identical(block, next)) return;
    block = next;
    final text = next.text;
    if (text != super.value.text) {
      final caret = selection.isValid ? selection.baseOffset.clamp(0, text.length) as int : text.length;
      super.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: caret));
    }
  }

  void _remapRuns(String oldText, String newText) {    if (oldText == newText) return;
    final maxPrefix = math.min(oldText.length, newText.length);
    var prefix = 0;
    while (prefix < maxPrefix && oldText[prefix] == newText[prefix]) {
      prefix++;
    }
    var suffix = 0;
    while (suffix < maxPrefix - prefix &&
        oldText[oldText.length - 1 - suffix] == newText[newText.length - 1 - suffix]) {
      suffix++;
    }
    final changeEndOld = oldText.length - suffix;
    final delta = newText.length - oldText.length;

    for (final run in block.runs) {
      if (run.end <= prefix) continue;
      if (run.start >= changeEndOld) {
        run.start += delta;
        run.end += delta;
      } else {
        final newStart = run.start < prefix ? run.start : prefix;
        run.start = newStart;
        run.end = math.max(newStart, run.end + delta);
      }
    }
    block.normalize();
  }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    return buildParagraphSpan(block, document, zoom: zoom);
  }

  /// Applies a character format to [start, end). A collapsed selection formats
  /// the whole paragraph, which is the behaviour most users expect from the
  /// toolbar when the caret sits inside a word.
  void applyFormat(CharFormat Function(CharFormat) transform, {bool wholeParagraphWhenCollapsed = true}) {
    final selection = this.selection;
    final hasSelection = selection.isValid && !selection.isCollapsed && selection.start < block.text.length;
    if (hasSelection) {
      final start = selection.start.clamp(0, block.text.length) as int;
      final end = selection.end.clamp(0, block.text.length) as int;
      block.applyCharFormat(start, end, transform);
      notifyListeners();
      if (start == 0 && end == block.text.length) {
        block.base = transform(block.base);
      }
      return;
    }
    if (wholeParagraphWhenCollapsed) {
      block.base = transform(block.base);
      for (var i = 0; i < block.runs.length; i++) {
        final run = block.runs[i];
        block.runs[i] = StyleRun(run.start, run.end, transform(run.format));
      }
      block.normalize();
      notifyListeners();
    }
  }

  CharFormat get caretFormat {
    final sel = selection;
    if (!sel.isValid) return block.base;
    return block.formatAt(sel.baseOffset.clamp(0, block.text.length) as int);
  }
}

/// Writer module controller: owns zoom, focus and the editing controllers.
class WriterController extends ChangeNotifier {
  WriterController(this.document) {
    document.addListener(_onDocumentChanged);
  }

  final TextDocument document;

  double _zoom = 1.0;
  bool showRuler = true;
  bool showGridlines = false;

  String? _activeBlockId;
  final Map<String, RichTextController> _editors = <String, RichTextController>{};
  final Map<String, FocusNode> _focusNodes = <String, FocusNode>{};

  bool _typingDirty = false;
  Timer? _reflow;

  double get zoom => _zoom;

  String? get activeBlockId => _activeBlockId;

  ParagraphBlock? get activeBlock {
    if (_activeBlockId == null) return null;
    final index = document.indexOfBlock(_activeBlockId!);
    if (index < 0) return null;
    final block = document.blocks[index];
    return block is ParagraphBlock ? block : null;
  }

  RichTextController? get activeEditor =>
      _activeBlockId == null ? null : _editors[_activeBlockId];

  void _onDocumentChanged() {
    // Text changes are pushed by the editors themselves; this hook keeps the
    // layout in sync when the model is edited from the ribbon.
    notifyListeners();
  }

  /// Editing re-flows on a short delay instead of on every keystroke. Rebuilding
  /// the page tree while a text field is focused makes the browser move focus
  /// around, which drops keystrokes (and crashes the web text input on older
  /// engines), so the paragraph keeps rendering itself while the user types.
  void _scheduleReflow() {
    _reflow?.cancel();
    _reflow = Timer(const Duration(milliseconds: 320), () {
      _reflow = null;
      notifyListeners();
    });
  }

  void flushReflow() {
    if (_reflow == null) return;
    _reflow!.cancel();
    _reflow = null;
    notifyListeners();
  }

  void setZoom(double value) {
    _zoom = value.clamp(0.4, 2.0);
    for (final editor in _editors.values) {
      editor.zoom = _zoom;
    }
    notifyListeners();
  }

  void toggleRuler() {
    showRuler = !showRuler;
    notifyListeners();
  }

  void activate(String? blockId) {
    if (_activeBlockId == blockId) return;
    _activeBlockId = blockId;
    notifyListeners();
  }

  RichTextController _createEditor(ParagraphBlock block) => RichTextController(
        block: block,
        document: document,
        zoom: _zoom,
        onBeforeEdit: _beginTypingBurst,
        onChanged: () => _onTyped(block),
        onParagraphBreak: (tail) => _splitParagraphAt(block, tail),
      );

  RichTextController editorFor(ParagraphBlock block) {
    final existing = _editors[block.id];
    if (existing != null) {
      if (!identical(existing.block, block)) existing.rebind(block);
      return existing;
    }
    final controller = _createEditor(block);
    _editors[block.id] = controller;
    return controller;
  }

  FocusNode focusFor(String blockId) => _focusNodes.putIfAbsent(blockId, () => FocusNode());

  void _beginTypingBurst() {
    if (_typingDirty) return;
    document.pushUndo('输入');
    _typingDirty = true;
  }

  void _onTyped(ParagraphBlock block) {
    document.touch(notify: false);
    _scheduleReflow();
  }

  /// Creates the paragraph that follows [block] after a line break.
  void _splitParagraphAt(ParagraphBlock block, String tail) {
    final index = document.indexOfBlock(block.id);
    if (index < 0) return;
    document.pushUndo('换行');
    final next = ParagraphBlock(
      id: newBlockId(),
      text: tail,
      type: block.type.isHeading ? BlockType.body : block.type,
      base: block.type.isHeading ? CharFormat.empty : block.base,
      align: block.align,
      lineHeight: block.lineHeight,
      indentLeftPt: block.indentLeftPt,
      spaceAfterPt: block.spaceAfterPt,
    );
    document.addBlock(next, index: index + 1);
    document.touch(notify: false);
    _activeBlockId = next.id;
    _typingDirty = false;
    notifyListeners();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      focusFor(next.id).requestFocus();
    });
  }

  /// Called when the user leaves a paragraph: closes the current undo burst.
  void endTypingBurst() {
    if (_typingDirty) {
      _typingDirty = false;
    }
    flushReflow();
  }

  /// Re-syncs every live editor with the model.
  ///
  /// Undo/redo replace the block instances, so editors are *rebound* rather than
  /// disposed: the widgets still hold them until the next build, and disposing a
  /// controller that a focused text field is using throws.
  void resetEditors() {
    final missing = <String>[];
    for (final entry in _editors.entries) {
      final index = document.indexOfBlock(entry.key);
      final block = index < 0 ? null : document.blocks[index];
      if (block is ParagraphBlock) {
        entry.value.rebind(block);
      } else {
        missing.add(entry.key);
      }
    }
    for (final id in missing) {
      _editors.remove(id);
    }
    _activeBlockId = null;
    _typingDirty = false;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Formatting commands
  // ---------------------------------------------------------------------------

  void _modify(String label, void Function(ParagraphBlock block, RichTextController? editor) action,
      {bool needEditor = true}) {
    final block = activeBlock;
    final editor = activeEditor;
    if (block == null) return;
    if (needEditor && editor == null) return;
    // Close the keystroke burst so the format change becomes its own undo step.
    if (_typingDirty) {
      _typingDirty = false;
    }
    document.pushUndo(label);
    action(block, editor);
    document.touch(notify: false);
    notifyListeners();
  }

  void toggleBold() => _modify('加粗', (b, e) => e?.applyFormat((f) => f.copyWith(bold: !_isBold(b))));

  bool _isBold(ParagraphBlock b) {
    final sel = activeEditor?.selection;
    if (sel != null && sel.isValid) return b.formatAt(sel.baseOffset.clamp(0, b.text.length) as int).bold;
    return b.base.bold;
  }

  bool get isBold => activeBlock == null ? false : _isBold(activeBlock!);
  bool get isItalic {
    final b = activeBlock;
    if (b == null) return false;
    final sel = activeEditor?.selection;
    final fmt = sel != null && sel.isValid ? b.formatAt(sel.baseOffset.clamp(0, b.text.length) as int) : b.base;
    return fmt.italic;
  }

  bool get isUnderline {
    final b = activeBlock;
    if (b == null) return false;
    final sel = activeEditor?.selection;
    final fmt = sel != null && sel.isValid ? b.formatAt(sel.baseOffset.clamp(0, b.text.length) as int) : b.base;
    return fmt.underline;
  }

  void toggleItalic() => _modify('倾斜', (b, e) => e?.applyFormat((f) => f.copyWith(italic: !isItalic)));
  void toggleUnderline() => _modify('下划线', (b, e) => e?.applyFormat((f) => f.copyWith(underline: !isUnderline)));
  void toggleStrike() => _modify('删除线', (b, e) => e?.applyFormat((f) => f.copyWith(strike: !f.strike)));

  void setColor(int? color) => _modify('字体颜色', (b, e) {
        e?.applyFormat((f) => f.copyWith(color: color, clearColor: color == null));
      });

  void setHighlight(int? color) => _modify('突出显示', (b, e) {
        e?.applyFormat((f) => f.copyWith(highlight: color, clearHighlight: color == null));
      });

  void setFontFamily(String family) => _modify('字体', (b, e) {
        e?.applyFormat((f) => f.copyWith(fontFamily: family));
      });

  void setFontSize(double size) => _modify('字号', (b, e) {
        e?.applyFormat((f) => f.copyWith(fontSize: size));
      });

  void increaseFontSize() {
    final current = activeBlock?.base.fontSize ?? blockTypeFontSize(activeBlock?.type ?? BlockType.body);
    setFontSize(current + 1);
  }

  void decreaseFontSize() {
    final current = activeBlock?.base.fontSize ?? blockTypeFontSize(activeBlock?.type ?? BlockType.body);
    setFontSize(math.max(5, current - 1));
  }

  void setAlign(int align) => _modify('对齐', (b, e) => b.align = align, needEditor: false);

  void setLineHeight(double height) => _modify('行距', (b, e) => b.lineHeight = height, needEditor: false);

  void setBlockType(BlockType type) => _modify('段落样式', (b, e) {
        b.type = type;
        if (type.isHeading) {
          b.base = b.base.copyWith(fontSize: blockTypeFontSize(type), bold: true);
        }
      }, needEditor: false);

  void toggleList(BlockType type) => _modify('项目符号', (b, e) {
        b.type = b.type == type ? BlockType.body : type;
      }, needEditor: false);

  void setIndent(double deltaPt) => _modify('缩进', (b, e) {
        b.indentLeftPt = math.max(0, b.indentLeftPt + deltaPt);
      }, needEditor: false);

  void insertParagraph() {
    final index = _activeBlockId == null ? document.blocks.length - 1 : document.indexOfBlock(_activeBlockId!);
    document.pushUndo('新建段落');
    final block = document.insertParagraphAfter(index);
    _activeBlockId = block.id;
    notifyListeners();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      focusFor(block.id).requestFocus();
    });
  }

  void insertTable(int rows, int columns) {
    final index = _activeBlockId == null ? document.blocks.length - 1 : document.indexOfBlock(_activeBlockId!);
    document.pushUndo('插入表格');
    final data = List<List<TableCellData>>.generate(
      rows,
      (_) => List<TableCellData>.generate(columns, (_) => TableCellData()),
    );
    final table = TableBlock(id: newBlockId(), rows: data, headerRow: true);
    document.addBlock(table, index: index + 1);
    document.addBlock(ParagraphBlock(id: newBlockId()), index: index + 2);
  }

  void insertPageBreak() {
    final index = _activeBlockId == null ? document.blocks.length - 1 : document.indexOfBlock(_activeBlockId!);
    document.pushUndo('分页符');
    document.addBlock(ParagraphBlock(id: newBlockId(), type: BlockType.pageBreak), index: index + 1);
  }

  void deleteParagraph() {
    final id = _activeBlockId;
    if (id == null) return;
    final index = document.indexOfBlock(id);
    if (index < 0) return;
    document.pushUndo('删除段落');
    document.removeBlockAt(index);
    resetEditors();
  }

  Future<void> copySelection() async {
    final block = activeBlock;
    if (block == null) return;
    final selection = activeEditor?.selection;
    final text = selection != null && selection.isValid && !selection.isCollapsed
        ? block.text.substring(selection.start, selection.end)
        : block.text;
    await Clipboard.setData(ClipboardData(text: text));
  }

  Future<void> cutSelection() async {
    final block = activeBlock;
    final editor = activeEditor;
    if (block == null || editor == null) return;
    await copySelection();
    final selection = editor.selection;
    document.pushUndo('剪切');
    if (selection.isValid && !selection.isCollapsed) {
      final text = block.text.replaceRange(selection.start, selection.end, '');
      editor.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: selection.start));
    } else {
      editor.value = const TextEditingValue(text: '');
    }
    document.touch(notify: false);
    notifyListeners();
  }

  Future<void> paste() async {
    final editor = activeEditor;
    if (editor == null) return;
    final data = await Clipboard.getData('text/plain');
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    final selection = editor.selection;
    final offset = selection.isValid ? selection.start : editor.text.length;
    final end = selection.isValid && !selection.isCollapsed ? selection.end : offset;
    final newText = editor.text.replaceRange(offset, end, text);
    document.pushUndo('粘贴');
    editor.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: offset + text.length),
    );
    document.touch(notify: false);
    notifyListeners();
  }

  void undo() {
    document.undo();
    resetEditors();
    _refocusFirstParagraph();
  }

  void redo() {
    document.redo();
    resetEditors();
    _refocusFirstParagraph();
  }

  /// Puts the caret back into the document after undo/redo, which rebuild the
  /// block list and therefore drop the focus.
  void _refocusFirstParagraph() {
    for (final block in document.blocks) {
      if (block is ParagraphBlock && block.type != BlockType.pageBreak) {
        _activeBlockId = block.id;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_editors.containsKey(block.id)) focusFor(block.id).requestFocus();
        });
        return;
      }
    }
  }

  @override
  void dispose() {
    _reflow?.cancel();
    _reflow = null;
    document.removeListener(_onDocumentChanged);
    for (final editor in _editors.values) {
      editor.dispose();
    }
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }
}
