import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

class PickedFile {
  PickedFile({required this.name, required this.bytes, this.path});

  final String name;
  final Uint8List bytes;
  final String? path;
}

class DirEntry {
  DirEntry(this.name, this.isDirectory, this.path);
  final String name;
  final bool isDirectory;
  final String path;
}

/// Desktop implementation backed by `dart:io`. The UI supplies its own file
/// browser dialog, so no native plugin is required.
class PlatformIo {
  PlatformIo._();

  static final PlatformIo instance = PlatformIo._();

  static const MethodChannel _channel = MethodChannel('folio_office/io');

  /// Android has no user visible filesystem, so the suite talks to the system
  /// document picker through a small method channel instead of raw paths.
  bool get isAndroid => Platform.isAndroid;

  bool get supportsPaths => !isAndroid;

  String get defaultDirectory {
    final env = Platform.environment;
    return env['HOME'] ?? env['USERPROFILE'] ?? Directory.current.path;
  }

  static const Map<String, String> _mimeByExtension = <String, String>{
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'csv': 'text/csv',
    'txt': 'text/plain',
    'html': 'text/html',
    'folio': 'application/json',
  };

  /// Opens the system file picker (Android) or returns null on desktop, where
  /// the built-in path browser is used instead.
  Future<PickedFile?> pickFile({List<String> extensions = const []}) async {
    if (!Platform.isAndroid) return null;
    final mimes = <String>{
      for (final ext in extensions) _mimeByExtension[ext.toLowerCase()] ?? '*/*',
    }.toList();
    final result = await _channel.invokeMapMethod<String, dynamic>('pick', <String, dynamic>{
      'mimeTypes': mimes.isEmpty ? <String>['*/*'] : mimes,
    });
    if (result == null) return null;
    final bytes = result['bytes'];
    final name = result['name'] as String?;
    if (bytes is! Uint8List || name == null) return null;
    return PickedFile(name: name, bytes: bytes);
  }

  /// Writes bytes through the system "create document" dialog on Android and
  /// falls back to a plain download elsewhere.
  Future<String?> saveWithPicker(String fileName, List<int> bytes,
      {String mime = 'application/octet-stream'}) async {
    if (Platform.isAndroid) {
      return _channel.invokeMethod<String>('save', <String, dynamic>{
        'name': fileName,
        'bytes': Uint8List.fromList(bytes),
        'mime': mime,
      });
    }
    download(fileName, bytes, mime: mime);
    return fileName;
  }

  Future<List<DirEntry>> listDirectory(String path) async {
    var target = path.trim();
    if (target.isEmpty) target = defaultDirectory;
    if (target.startsWith('~')) {
      target = defaultDirectory + target.substring(1);
    }
    final dir = Directory(target);
    if (!await dir.exists()) return <DirEntry>[];
    final entries = <DirEntry>[];
    try {
      await for (final entity in dir.list(followLinks: false)) {
        final name = entity.path.split(Platform.pathSeparator).last;
        if (name.startsWith('.')) continue;
        final isDir = entity is Directory;
        if (!isDir && entity is! File) continue;
        entries.add(DirEntry(name, isDir, entity.path));
      }
    } catch (_) {
      return entries;
    }
    entries.sort((a, b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return entries;
  }

  Future<List<DirEntry>> parentChain(String path) async => <DirEntry>[];

  Future<PickedFile?> readPath(String path) async {
    var target = path.trim();
    if (target.startsWith('~')) target = defaultDirectory + target.substring(1);
    final file = File(target);
    if (!await file.exists()) return null;
    return PickedFile(
      name: target.split(Platform.pathSeparator).last,
      bytes: await file.readAsBytes(),
      path: target,
    );
  }

  Future<String?> writePath(String path, List<int> bytes) async {
    var target = path.trim();
    if (target.startsWith('~')) target = defaultDirectory + target.substring(1);
    try {
      final file = File(target);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes);
      return target;
    } catch (_) {
      return null;
    }
  }

  Future<bool> exists(String path) async {
    var target = path.trim();
    if (target.startsWith('~')) target = defaultDirectory + target.substring(1);
    return File(target).exists();
  }

  void download(String fileName, List<int> bytes, {String mime = 'application/octet-stream'}) {
    final dir = Directory('${defaultDirectory}/Downloads');
    final target = dir.existsSync() ? '${dir.path}/$fileName' : '$fileName';
    File(target).writeAsBytesSync(bytes);
  }
}
