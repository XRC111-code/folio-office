import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'document.dart';
import 'filter.dart';
import 'io/ooxml_package.dart';
import 'io/platform_io.dart';

class UnsupportedFormatException implements Exception {
  UnsupportedFormatException(this.fileName);
  final String fileName;

  @override
  String toString() => '无法识别文件格式：$fileName';
}

class OpenResult {
  OpenResult(this.document, this.format, this.bytes);
  final OfficeDocument document;
  final OfficeFormat format;
  final Uint8List bytes;
}

/// Central place that turns bytes into documents and back, using the filter
/// registry. The UI never talks to a concrete filter directly.
class DocumentService {
  DocumentService._();

  static Future<OpenResult> open(String fileName, List<int> bytes) async {
    final probe = FileProbe(fileName, Uint8List.fromList(bytes));
    final filter = FilterRegistry.instance.detect(probe);
    if (filter == null) throw UnsupportedFormatException(fileName);
    final document = await filter.importDocument(probe);
    document.title = probe.baseName;
    document.formatId = filter.format.id;
    document.markSaved();
    document.clearHistory();
    return OpenResult(document, filter.format, Uint8List.fromList(bytes));
  }

  static Future<Uint8List> save(OfficeDocument document, OfficeFormat format) async {
    OfficeFilter? filter = FilterRegistry.instance.byId(format.id);
    filter ??= FilterRegistry.instance.defaultExport(document.kind);
    if (filter == null) throw UnsupportedError('没有可用的导出过滤器：${format.name}');
    final bytes = await filter.exportDocument(document);
    document.formatId = filter.format.id;
    return bytes;
  }

  static Future<String?> writeToPath(String path, List<int> bytes) =>
      PlatformIo.instance.writePath(path, bytes);

  /// Android / web: hand the bytes to the platform save dialog (or download).
  static Future<String?> saveWithPicker(String fileName, List<int> bytes, String mime) =>
      PlatformIo.instance.saveWithPicker(fileName, bytes, mime: mime);

  static void download(String fileName, List<int> bytes, String mime) =>
      PlatformIo.instance.download(fileName, bytes, mime: mime);

  static Future<PickedFile?> pickFile(List<String> extensions) =>
      PlatformIo.instance.pickFile(extensions: extensions);

  /// Extensions offered in the open dialog, derived from registered filters.
  static List<String> get openableExtensions {
    final set = <String>{};
    for (final f in FilterRegistry.instance.filters) {
      if (f.format.canImport) set.add(f.format.extension);
    }
    return set.toList()..sort();
  }

  static List<OfficeFormat> formatsFor(DocKind kind, {bool forExport = false}) =>
      FilterRegistry.instance.formatsFor(kind, forExport: forExport);

  static OfficeFormat? defaultFormatFor(DocKind kind) => FilterRegistry.instance.defaultExport(kind)?.format;

  static String suggestedFileName(OfficeDocument document, OfficeFormat format) {
    final base = document.title.trim().isEmpty ? '无标题' : document.title.trim();
    return '$base.${format.extension}';
  }

  static OoxmlPackage? packageOf(List<int> bytes) {
    try {
      return OoxmlPackage.decode(bytes);
    } catch (_) {
      return null;
    }
  }

  static void debugLog(String message) {
    if (kDebugMode) debugPrint('[Folio] $message');
  }
}
