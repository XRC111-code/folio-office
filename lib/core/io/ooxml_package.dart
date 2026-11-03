import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// Thin wrapper around an OPC (Open Packaging Conventions) zip container.
///
/// Both LibreOffice and Univer rely on the fact that OOXML files are just zip
/// archives plus an XML part graph; this class hides that plumbing from the
/// individual filters.
class OoxmlPackage {
  OoxmlPackage._(this.archive, this.parts, this.contentTypesRaw);

  final Archive archive;

  /// Lower-cased part name -> original name.
  final Map<String, String> parts;
  final String contentTypesRaw;

  static List<int>? _asBytes(dynamic content) {
    if (content == null) return null;
    if (content is Uint8List) return content;
    if (content is List<int>) return content;
    return null;
  }

  static OoxmlPackage decode(List<int> bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final parts = <String, String>{};
    final buffer = StringBuffer();
    for (final file in archive.files) {
      final name = file.name.replaceAll('\\', '/');
      parts[name.toLowerCase()] = name;
      if (name.toLowerCase() == '[content_types].xml') {
        final data = _asBytes(file.content);
        if (data != null) buffer.write(utf8.decode(data, allowMalformed: true));
      }
    }
    return OoxmlPackage._(archive, parts, buffer.toString());
  }

  bool hasPart(String name) => parts.containsKey(name.replaceAll('\\', '/').toLowerCase());

  String? readText(String name) {
    final real = parts[name.replaceAll('\\', '/').toLowerCase()];
    if (real == null) return null;
    final file = archive.findFile(real);
    final data = _asBytes(file?.content);
    if (data == null) return null;
    return utf8.decode(data, allowMalformed: true);
  }

  XmlDocument? readXml(String name) {
    final text = readText(name);
    if (text == null || text.trim().isEmpty) return null;
    try {
      return XmlDocument.parse(text);
    } catch (_) {
      return null;
    }
  }

  Uint8List? readBytes(String name) {
    final real = parts[name.replaceAll('\\', '/').toLowerCase()];
    if (real == null) return null;
    final data = _asBytes(archive.findFile(real)?.content);
    return data == null ? null : Uint8List.fromList(data);
  }

  /// Returns the target of a relationship id inside the given `.rels` part.
  String? relationshipTarget(String relsPath, String rId) {
    final doc = readXml(relsPath);
    if (doc == null) return null;
    for (final rel in doc.findAllElements('Relationship')) {
      if (rel.getAttribute('Id') == rId) return rel.getAttribute('Target');
    }
    return null;
  }

  /// Every part whose name matches [pattern] (case insensitive).
  List<String> partsMatching(RegExp pattern) {
    final result = <String>[];
    for (final name in parts.keys) {
      if (pattern.hasMatch(name)) result.add(parts[name]!);
    }
    result.sort();
    return result;
  }
}

/// Builds an OPC package part by part.
class OoxmlWriter {
  OoxmlWriter() {
    addText(
      '[Content_Types].xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '</Types>',
    );
  }

  final Map<String, String> _textParts = {};
  final Map<String, List<int>> _binaryParts = {};

  void addText(String name, String content) => _textParts[name] = content;
  void addBytes(String name, List<int> bytes) => _binaryParts[name] = bytes;

  void addXmlPart(String name, String content, String contentType) {
    _textParts[name] = content;
    addOverride(name, contentType);
  }

  /// Registers an `<Override>` entry in `[Content_Types].xml`.
  void addOverride(String partName, String contentType) {
    final current = _textParts['[Content_Types].xml']!;
    final entry = '<Override PartName="/$partName" ContentType="$contentType"/>';
    if (current.contains(entry)) return;
    _textParts['[Content_Types].xml'] =
        current.replaceFirst('</Types>', '$entry</Types>');
  }

  /// Registers a `<Default Extension=...>` entry in `[Content_Types].xml`.
  void addDefaultExtension(String extension, String contentType) {
    final current = _textParts['[Content_Types].xml']!;
    final entry = '<Default Extension="$extension" ContentType="$contentType"/>';
    if (current.contains('Extension="$extension"')) return;
    _textParts['[Content_Types].xml'] =
        current.replaceFirst('</Types>', '$entry</Types>');
  }

  void addRelationships(String partName, List<Map<String, String>> rels) {
    final buffer = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">');
    for (final rel in rels) {
      buffer.write('<Relationship Id="${rel['id']}" Type="${rel['type']}" Target="${rel['target']}"');
      if (rel.containsKey('mode')) buffer.write(' TargetMode="${rel['mode']}"');
      buffer.write('/>');
    }
    buffer.write('</Relationships>');
    _textParts[partName] = buffer.toString();
  }

  Uint8List encode() {
    final archive = Archive();
    _textParts.forEach((name, content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    });
    _binaryParts.forEach((name, bytes) {
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    });
    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded ?? <int>[]);
  }

  static String escape(String value) => XmlText(value).toXmlString();
}
