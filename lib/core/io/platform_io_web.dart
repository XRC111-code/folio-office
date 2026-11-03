import 'dart:async';
import 'dart:html' as html;
import 'dart:typed_data';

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

/// Browser implementation: file selection goes through a hidden `<input>`,
/// saving triggers a download.
class PlatformIo {
  PlatformIo._();

  static final PlatformIo instance = PlatformIo._();

  bool get isAndroid => false;

  bool get supportsPaths => false;

  String get defaultDirectory => '/';

  Future<PickedFile?> pickFile({List<String> extensions = const []}) {
    final completer = Completer<PickedFile?>();
    final input = html.FileUploadInputElement();
    if (extensions.isNotEmpty) {
      input.accept = extensions.map((e) => '.$e').join(',');
    }
    input.style.display = 'none';
    html.document.body?.append(input);
    var settled = false;

    void finish(PickedFile? file) {
      if (settled) return;
      settled = true;
      input.remove();
      if (!completer.isCompleted) completer.complete(file);
    }

    input.onChange.listen((_) {
      final files = input.files;
      if (files == null || files.isEmpty) {
        finish(null);
        return;
      }
      final file = files.first;
      final reader = html.FileReader();
      reader.onError.listen((_) => finish(null));
      reader.onLoadEnd.listen((_) {
        final result = reader.result;
        Uint8List bytes;
        if (result is ByteBuffer) {
          bytes = result.asUint8List();
        } else if (result is Uint8List) {
          bytes = result;
        } else {
          finish(null);
          return;
        }
        finish(PickedFile(name: file.name, bytes: bytes));
      });
      reader.readAsArrayBuffer(file);
    });

    input.click();
    // Give the user a chance to cancel: if nothing happens in 10 minutes, abort.
    Timer(const Duration(minutes: 10), () => finish(null));
    return completer.future;
  }

  Future<String?> saveWithPicker(String fileName, List<int> bytes,
      {String mime = 'application/octet-stream'}) async {
    download(fileName, bytes, mime: mime);
    return fileName;
  }

  Future<List<DirEntry>> listDirectory(String path) async => <DirEntry>[];

  Future<PickedFile?> readPath(String path) async => null;

  Future<String?> writePath(String path, List<int> bytes) async => null;

  void download(String fileName, List<int> bytes, {String mime = 'application/octet-stream'}) {
    final blob = html.Blob(<Object>[bytes], mime);
    final url = html.Url.createObjectUrlFromBlob(blob);
    final anchor = html.AnchorElement(href: url)
      ..download = fileName
      ..style.display = 'none';
    html.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    Timer(const Duration(seconds: 2), () => html.Url.revokeObjectUrl(url));
  }
}
