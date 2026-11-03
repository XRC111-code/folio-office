import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'units.dart';

/// The three application families of the suite (Writer / Sheets / Slides),
/// mirroring LibreOffice's text / calc / impress module split.
enum DocKind { text, sheet, slide }

extension DocKindX on DocKind {
  String get label {
    switch (this) {
      case DocKind.text:
        return '文字';
      case DocKind.sheet:
        return '表格';
      case DocKind.slide:
        return '演示';
    }
  }

  String get moduleName {
    switch (this) {
      case DocKind.text:
        return 'Writer';
      case DocKind.sheet:
        return 'Sheets';
      case DocKind.slide:
        return 'Slides';
    }
  }
}

int _docSeq = 0;

String nextDocumentId() => 'doc_${DateTime.now().microsecondsSinceEpoch}_${_docSeq++}';

class _UndoEntry {
  _UndoEntry(this.label, this.state, this.time);
  final String label;
  final Map<String, dynamic> state;
  final DateTime time;
}

/// Base class of every document in the suite.
///
/// Undo/redo is snapshot based: a full serialisable snapshot is pushed *before*
/// a mutation happens. This keeps every command (typing, formatting, formula
/// recalc, shape move...) automatically undoable without bespoke inverse
/// operations, which is what Univer achieves with its mutation/command stack.
abstract class OfficeDocument extends ChangeNotifier {
  OfficeDocument({required this.kind, required this.id, required this.title});

  final String id;
  final DocKind kind;

  String title;
  String? path;
  String? formatId;

  bool _dirty = false;
  bool get dirty => _dirty;

  bool _silent = false;
  bool _restoring = false;

  final List<_UndoEntry> _undoStack = [];
  final List<_UndoEntry> _redoStack = [];
  static const int _maxHistory = 120;

  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;
  String? get undoLabel => _undoStack.isEmpty ? null : _undoStack.last.label;
  String? get redoLabel => _redoStack.isEmpty ? null : _redoStack.last.label;

  String get fileBaseName =>
      path == null || path!.isEmpty ? title : path!.split(RegExp(r'[\\/]')).last;

  /// Snapshot of the complete document model.
  Map<String, dynamic> toJson();

  /// Applies a snapshot produced by [toJson].
  void applyJson(Map<String, dynamic> json);

  /// Pushes the current state as the undo anchor for [label].
  ///
  /// Consecutive calls with the same label inside [coalesceMs] are merged so a
  /// burst of keystrokes becomes a single undo step.
  void pushUndo(String label, {int coalesceMs = 600}) {
    if (_restoring) return;
    final now = DateTime.now();
    if (_undoStack.isNotEmpty) {
      final top = _undoStack.last;
      if (top.label == label && now.difference(top.time).inMilliseconds < coalesceMs) {
        _undoStack[_undoStack.length - 1] = _UndoEntry(label, top.state, now);
        _redoStack.clear();
        return;
      }
    }
    _undoStack.add(_UndoEntry(label, _snapshot(), now));
    if (_undoStack.length > _maxHistory) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  /// Pushes an externally captured snapshot as the undo anchor. Used by the
  /// text editor, which captures the model before a typing burst starts.
  void pushUndoState(String label, Map<String, dynamic> state) {
    if (_restoring) return;
    _undoStack.add(_UndoEntry(label, state, DateTime.now()));
    if (_undoStack.length > _maxHistory) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  Map<String, dynamic> _snapshot() {
    try {
      return toJson();
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  void undo() {
    if (_undoStack.isEmpty) return;
    final entry = _undoStack.removeLast();
    _redoStack.add(_UndoEntry(entry.label, _snapshot(), DateTime.now()));
    _restore(entry.state);
  }

  void redo() {
    if (_redoStack.isEmpty) return;
    final entry = _redoStack.removeLast();
    _undoStack.add(_UndoEntry(entry.label, _snapshot(), DateTime.now()));
    _restore(entry.state);
  }

  void _restore(Map<String, dynamic> state) {
    _restoring = true;
    try {
      applyJson(state);
    } finally {
      _restoring = false;
    }
    _dirty = true;
    notifyListeners();
  }

  void clearHistory() {
    _undoStack.clear();
    _redoStack.clear();
  }

  /// Marks the document modified and schedules a repaint.
  void touch({bool notify = true}) {
    if (!_silent) _dirty = true;
    if (notify) notifyListeners();
  }

  void markSaved() {
    _dirty = false;
    notifyListeners();
  }

  /// Blocks dirty-tracking while running bulk updates (e.g. filter import).
  void withSilentUpdate(void Function() body) {
    final prev = _silent;
    _silent = true;
    _dirty = false;
    try {
      body();
    } finally {
      _silent = prev;
    }
  }

  /// Total page/sheet/slide count for the status bar.
  int get pageCount => 1;

  /// Short statistics string for the status bar.
  String get statistics => '';

  PageSetup get pageSetup => PageSetup();

  @override
  void dispose() {
    _undoStack.clear();
    _redoStack.clear();
    super.dispose();
  }
}

/// Formats a byte count for the UI.
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
  final mb = kb / 1024;
  return '${mb.toStringAsFixed(2)} MB';
}

/// Rounds to [digits] decimals, keeping integers clean.
String formatNumberCompact(num v, {int digits = 2}) {
  if (v == v.roundToDouble() && v.abs() < 1e15) return v.round().toString();
  return v.toStringAsFixed(digits);
}

/// Inserts group separators into the integer part of a number string.
String groupThousands(String intPart) {
  final negative = intPart.startsWith('-');
  final digits = negative ? intPart.substring(1) : intPart;
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return negative ? '-$buffer' : buffer.toString();
}

double clampDouble(double v, double lo, double hi) => math.min(hi, math.max(lo, v));
