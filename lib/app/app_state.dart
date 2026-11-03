import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../core/document.dart';
import '../core/document_service.dart';
import '../core/filter.dart';
import '../core/io/platform_io.dart';
import '../model/slide/presentation.dart';
import '../model/sheet/workbook.dart';
import '../model/text/text_document.dart';

class RecentEntry {
  RecentEntry({
    required this.title,
    required this.kind,
    required this.formatId,
    required this.size,
    this.path,
    this.bytes,
    DateTime? time,
  }) : time = time ?? DateTime.now();

  final String title;
  final DocKind kind;
  final String formatId;
  final int size;
  final String? path;
  final Uint8List? bytes;
  final DateTime time;

  String get extension {
    final idx = title.lastIndexOf('.');
    return idx > 0 ? title.substring(idx + 1) : '';
  }

  String get displayTitle => title;
}

/// Application level state: the open document list (WPS' multi-tab workspace),
/// the active document, recent files and transient status messages.
class AppState extends ChangeNotifier {
  AppState();

  final List<OfficeDocument> documents = <OfficeDocument>[];
  final List<RecentEntry> recent = <RecentEntry>[];

  int _activeIndex = -1;
  int get activeIndex => _activeIndex;

  OfficeDocument? get activeDocument =>
      _activeIndex >= 0 && _activeIndex < documents.length ? documents[_activeIndex] : null;

  bool get hasDocuments => documents.isNotEmpty;

  String? toast;
  bool toastIsError = false;
  Timer? _toastTimer;

  void showToast(String message, {bool isError = false}) {
    toast = message;
    toastIsError = isError;
    notifyListeners();
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(seconds: 3), () {
      if (toast == message) {
        toast = null;
        notifyListeners();
      }
    });
  }

  TextDocument newTextDocument({String? title}) {
    final doc = TextDocument.blank(title: title ?? '无标题文档');
    addDocument(doc);
    return doc;
  }

  Workbook newWorkbook({String? title}) {
    final wb = Workbook(title: title ?? '无标题表格');
    wb.sheets.first.name = 'Sheet1';
    addDocument(wb);
    return wb;
  }

  Presentation newPresentation({String? title}) {
    final p = Presentation.blank(title: title ?? '无标题演示');
    addDocument(p);
    return p;
  }

  void addDocument(OfficeDocument document, {String? path}) {
    document.path = path;
    documents.add(document);
    _activeIndex = documents.length - 1;
    notifyListeners();
  }

  Future<OfficeDocument?> openFile(String fileName, List<int> bytes, {String? path}) async {
    try {
      final result = await DocumentService.open(fileName, bytes);
      addDocument(result.document, path: path);
      _remember(result.document, fileName, bytes.length, result.format.id);
      return result.document;
    } catch (e) {
      showToast('打开失败：$e', isError: true);
      return null;
    }
  }

  String get lastDirectory => PlatformIo.instance.defaultDirectory;

  Future<Uint8List?> readPath(String path) async {
    try {
      final file = await PlatformIo.instance.readPath(path);
      return file?.bytes;
    } catch (_) {
      return null;
    }
  }

  void _remember(OfficeDocument doc, String fileName, int size, String formatId) {
    recent.removeWhere((r) => r.title == fileName && r.path == doc.path);
    recent.insert(
      0,
      RecentEntry(
        title: fileName,
        kind: doc.kind,
        formatId: formatId,
        size: size,
        path: doc.path,
      ),
    );
    while (recent.length > 10) {
      recent.removeLast();
    }
  }

  void activate(int index) {
    if (index < 0 || index >= documents.length) return;
    _activeIndex = index;
    notifyListeners();
  }

  /// Returns true when the document was closed.
  bool closeDocument(int index) {
    if (index < 0 || index >= documents.length) return false;
    final doc = documents.removeAt(index);
    doc.dispose();
    if (documents.isEmpty) {
      _activeIndex = -1;
    } else if (_activeIndex >= documents.length) {
      _activeIndex = documents.length - 1;
    } else if (index < _activeIndex) {
      _activeIndex--;
    }
    notifyListeners();
    return true;
  }

  void closeAll() {
    for (final doc in documents) {
      doc.dispose();
    }
    documents.clear();
    _activeIndex = -1;
    notifyListeners();
  }

  void rememberSaved(OfficeDocument document, String fileName, int size) {
    recent.removeWhere((r) => r.path != null && r.path == document.path);
    recent.insert(
      0,
      RecentEntry(
        title: fileName,
        kind: document.kind,
        formatId: document.formatId ?? '',
        size: size,
        path: document.path,
      ),
    );
    while (recent.length > 10) {
      recent.removeLast();
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    for (final doc in documents) {
      doc.dispose();
    }
    super.dispose();
  }
}

class OfficeScope extends InheritedNotifier<AppState> {
  const OfficeScope({Key? key, required AppState state, required Widget child})
      : super(key: key, notifier: state, child: child);

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<OfficeScope>();
    assert(scope != null, 'OfficeScope not found in the widget tree');
    return scope!.notifier!;
  }

  static AppState read(BuildContext context) {
    final element = context.getElementForInheritedWidgetOfExactType<OfficeScope>();
    final scope = element?.widget as OfficeScope?;
    return scope!.notifier!;
  }
}
