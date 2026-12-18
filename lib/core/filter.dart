import 'dart:convert';
import 'dart:typed_data';

import 'document.dart';
import 'io/ooxml_package.dart';

/// Describes one import/export filter, similar to a LibreOffice `SfxFilter`.
class OfficeFormat {
  const OfficeFormat({
    required this.id,
    required this.name,
    required this.extension,
    required this.mime,
    required this.kind,
    this.canImport = true,
    this.canExport = true,
    this.binary = true,
    this.description = '',
  });

  final String id;
  final String name;
  final String extension;
  final String mime;
  final DocKind kind;
  final bool canImport;
  final bool canExport;
  final bool binary;
  final String description;

  String get extensionUpper => extension.toUpperCase();
}

/// A file (or byte buffer) handed to the filter chain for detection/import.
class FileProbe {
  FileProbe(this.fileName, this.bytes);

  final String fileName;
  final List<int> bytes;

  late final String extension = _extensionOf(fileName);

  OoxmlPackage? _package;
  bool _packageParsed = false;

  static String _extensionOf(String name) {
    final idx = name.lastIndexOf('.');
    if (idx < 0 || idx == name.length - 1) return '';
    return name.substring(idx + 1).toLowerCase();
  }

  String get baseName {
    final base = fileName.split(RegExp(r'[\\/]')).last;
    final idx = base.lastIndexOf('.');
    return idx <= 0 ? base : base.substring(0, idx);
  }

  bool get isZip =>
      bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4B && bytes[2] == 0x03 && bytes[3] == 0x04;

  /// OLE2 compound-file signature (legacy doc/xls/ppt and WPS formats).
  bool get isCfb =>
      bytes.length > 8 &&
      bytes[0] == 0xD0 &&
      bytes[1] == 0xCF &&
      bytes[2] == 0x11 &&
      bytes[3] == 0xE0 &&
      bytes[4] == 0xA1 &&
      bytes[5] == 0xB1 &&
      bytes[6] == 0x1A &&
      bytes[7] == 0xE1;

  OoxmlPackage? get package {
    if (!_packageParsed) {
      _packageParsed = true;
      if (isZip) {
        try {
          _package = OoxmlPackage.decode(bytes);
        } catch (_) {
          _package = null;
        }
      }
    }
    return _package;
  }

  bool hasPart(String name) => package?.hasPart(name) ?? false;

  String? readText(String name) {
    if (!isZip) {
      // Plain text formats: tolerate BOM / GBK-ish content by falling back to
      // latin1 when UTF-8 decoding fails.
      try {
        return utf8.decode(bytes, allowMalformed: true);
      } catch (_) {
        return latin1.decode(bytes, allowInvalid: true);
      }
    }
    return package?.readText(name);
  }

  /// Inspects `[Content_Types].xml` the same way LibreOffice's OOXML detector
  /// does, so renamed files still open with the right module.
  String? get ooxmlFamily {
    final pkg = package;
    if (pkg == null) return null;
    final types = pkg.contentTypesRaw;
    // Embedded workbooks / documents also add their content types to the
    // package, so identify the family from the main part override first.
    if (RegExp(r'PartName="/word/document\.xml"[^>]*wordprocessingml').hasMatch(types)) {
      return 'word';
    }
    if (RegExp(r'PartName="/xl/workbook\.xml"[^>]*spreadsheetml').hasMatch(types)) {
      return 'excel';
    }
    if (RegExp(r'PartName="/ppt/presentation\.xml"[^>]*presentationml').hasMatch(types)) {
      return 'powerpoint';
    }
    if (types.contains('wordprocessingml')) return 'word';
    if (types.contains('spreadsheetml')) return 'excel';
    if (types.contains('presentationml')) return 'powerpoint';
    return null;
  }
}

/// A format filter: detect -> import into a document model, export from it.
abstract class OfficeFilter {
  OfficeFormat get format;

  /// 0 = cannot handle, 100 = certain. Extension match is worth 40 points and a
  /// content type check adds 60.
  int match(FileProbe probe) {
    var score = 0;
    if (probe.extension == format.extension) score += 40;
    final family = probe.ooxmlFamily;
    if (family != null && _family == family) score += 60;
    return score;
  }

  String get _family {
    switch (format.kind) {
      case DocKind.text:
        return 'word';
      case DocKind.sheet:
        return 'excel';
      case DocKind.slide:
        return 'powerpoint';
    }
  }

  Future<OfficeDocument> importDocument(FileProbe probe);

  Future<Uint8List> exportDocument(OfficeDocument document);
}

class FilterRegistry {
  FilterRegistry._();

  static final FilterRegistry instance = FilterRegistry._();

  final List<OfficeFilter> _filters = [];
  bool _bootstrapped = false;

  void register(OfficeFilter filter) {
    _filters.removeWhere((f) => f.format.id == filter.format.id);
    _filters.add(filter);
  }

  void registerAll(Iterable<OfficeFilter> filters) => filters.forEach(register);

  List<OfficeFilter> get filters => List.unmodifiable(_filters);

  void ensureBootstrapped() {
    if (_bootstrapped) return;
    _bootstrapped = true;
  }

  /// Picks the best filter for [probe]; returns null when nothing matches.
  OfficeFilter? detect(FileProbe probe) {
    OfficeFilter? best;
    var bestScore = 0;
    for (final f in _filters) {
      if (!f.format.canImport) continue;
      final score = f.match(probe);
      if (score > bestScore) {
        best = f;
        bestScore = score;
      }
    }
    return best;
  }

  OfficeFilter? byId(String? id) {
    if (id == null) return null;
    for (final f in _filters) {
      if (f.format.id == id) return f;
    }
    return null;
  }

  OfficeFilter? byExtension(String ext, DocKind kind) {
    for (final f in _filters) {
      if (f.format.extension == ext && f.format.kind == kind) return f;
    }
    for (final f in _filters) {
      if (f.format.extension == ext) return f;
    }
    return null;
  }

  OfficeFilter? defaultExport(DocKind kind) {
    for (final f in _filters) {
      if (f.format.kind == kind && f.format.canExport && f.format.binary) return f;
    }
    return null;
  }

  List<OfficeFormat> formatsFor(DocKind kind, {bool forExport = false}) {
    final result = <OfficeFormat>[];
    for (final f in _filters) {
      if (f.format.kind != kind) continue;
      if (forExport && !f.format.canExport) continue;
      if (!forExport && !f.format.canImport) continue;
      result.add(f.format);
    }
    return result;
  }
}
