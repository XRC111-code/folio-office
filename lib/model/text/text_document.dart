import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../core/document.dart';
import '../../core/units.dart';

/// Character level formatting. Stored as plain data so it can be serialised
/// (undo snapshots, .folio native format, OOXML runs).
class CharFormat {
  const CharFormat({
    this.fontFamily,
    this.fontSize,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.color,
    this.highlight,
    this.superscript = false,
    this.subscript = false,
  });

  final String? fontFamily;
  final double? fontSize;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strike;
  final int? color;
  final int? highlight;
  final bool superscript;
  final bool subscript;

  static const CharFormat empty = CharFormat();

  CharFormat copyWith({
    String? fontFamily,
    double? fontSize,
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strike,
    int? color,
    int? highlight,
    bool? superscript,
    bool? subscript,
    bool clearColor = false,
    bool clearHighlight = false,
  }) {
    return CharFormat(
      fontFamily: fontFamily ?? this.fontFamily,
      fontSize: fontSize ?? this.fontSize,
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      underline: underline ?? this.underline,
      strike: strike ?? this.strike,
      color: clearColor ? null : (color ?? this.color),
      highlight: clearHighlight ? null : (highlight ?? this.highlight),
      superscript: superscript ?? this.superscript,
      subscript: subscript ?? this.subscript,
    );
  }

  /// Overlays [other] on top of this format (runs merged with paragraph base).
  CharFormat merge(CharFormat? other) {
    if (other == null) return this;
    return CharFormat(
      fontFamily: other.fontFamily ?? fontFamily,
      fontSize: other.fontSize ?? fontSize,
      bold: other.bold || bold,
      italic: other.italic || italic,
      underline: other.underline || underline,
      strike: other.strike || strike,
      color: other.color ?? color,
      highlight: other.highlight ?? highlight,
      superscript: other.superscript || superscript,
      subscript: other.subscript || subscript,
    );
  }

  Map<String, dynamic> toJson() => {
        if (fontFamily != null) 'f': fontFamily,
        if (fontSize != null) 's': fontSize,
        if (bold) 'b': 1,
        if (italic) 'i': 1,
        if (underline) 'u': 1,
        if (strike) 'st': 1,
        if (color != null) 'c': color,
        if (highlight != null) 'h': highlight,
        if (superscript) 'sup': 1,
        if (subscript) 'sub': 1,
      };

  static CharFormat fromJson(Map<String, dynamic>? json) {
    if (json == null) return empty;
    return CharFormat(
      fontFamily: json['f'] as String?,
      fontSize: (json['s'] as num?)?.toDouble(),
      bold: json['b'] == 1,
      italic: json['i'] == 1,
      underline: json['u'] == 1,
      strike: json['st'] == 1,
      color: json['c'] as int?,
      highlight: json['h'] as int?,
      superscript: json['sup'] == 1,
      subscript: json['sub'] == 1,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CharFormat &&
      other.fontFamily == fontFamily &&
      other.fontSize == fontSize &&
      other.bold == bold &&
      other.italic == italic &&
      other.underline == underline &&
      other.strike == strike &&
      other.color == color &&
      other.highlight == highlight &&
      other.superscript == superscript &&
      other.subscript == subscript;

  @override
  int get hashCode => Object.hash(fontFamily, fontSize, bold, italic, underline, strike, color, highlight);
}

/// A styled slice of a paragraph, in plain-text offsets.
class StyleRun {
  StyleRun(this.start, this.end, this.format);

  int start;
  int end;
  CharFormat format;

  StyleRun copy() => StyleRun(start, end, format);

  Map<String, dynamic> toJson() => {'a': start, 'b': end, 'c': format.toJson()};

  static StyleRun fromJson(Map<String, dynamic> json) => StyleRun(
        (json['a'] as num).toInt(),
        (json['b'] as num).toInt(),
        CharFormat.fromJson(json['c'] as Map<String, dynamic>?),
      );
}

enum BlockType { body, heading1, heading2, heading3, bullet, numbered, quote, pageBreak, table }

extension BlockTypeX on BlockType {
  bool get isList => this == BlockType.bullet || this == BlockType.numbered;

  bool get isHeading => this == BlockType.heading1 || this == BlockType.heading2 || this == BlockType.heading3;

  int get headingLevel {
    switch (this) {
      case BlockType.heading1:
        return 1;
      case BlockType.heading2:
        return 2;
      case BlockType.heading3:
        return 3;
      default:
        return 0;
    }
  }

  String get label {
    switch (this) {
      case BlockType.body:
        return '正文';
      case BlockType.heading1:
        return '标题 1';
      case BlockType.heading2:
        return '标题 2';
      case BlockType.heading3:
        return '标题 3';
      case BlockType.bullet:
        return '项目符号';
      case BlockType.numbered:
        return '编号';
      case BlockType.quote:
        return '引用';
      case BlockType.pageBreak:
        return '分页符';
      case BlockType.table:
        return '表格';
    }
  }
}

class TextAlignKind {
  static const left = 0;
  static const center = 1;
  static const right = 2;
  static const justify = 3;
}

abstract class DocBlock {
  DocBlock(this.id);

  final String id;

  String get plainText;

  Map<String, dynamic> toJson();

  static DocBlock fromJson(Map<String, dynamic> json) {
    final type = json['t'] as String? ?? 'p';
    if (type == 'table') return TableBlock.fromJson(json);
    if (type == 'image') return ImageBlock.fromJson(json);
    return ParagraphBlock.fromJson(json);
  }
}

class ParagraphBlock extends DocBlock {
  ParagraphBlock({
    required String id,
    this.text = '',
    List<StyleRun>? runs,
    this.base = CharFormat.empty,
    this.type = BlockType.body,
    this.align = TextAlignKind.left,
    this.lineHeight = 1.5,
    this.indentLeftPt = 0,
    this.firstLineIndentPt = 0,
    this.spaceBeforePt = 0,
    this.spaceAfterPt = 6,
    this.listLevel = 0,
    this.pageBreakBefore = false,
    this.bottomBorderColor,
    this.bottomBorderWidthPt = 0,
    this.bottomBorderSpacePt = 0,
  })  : runs = runs ?? <StyleRun>[],
        super(id);

  String text;
  List<StyleRun> runs;
  CharFormat base;
  BlockType type;
  int align;
  double lineHeight;
  double indentLeftPt;
  double firstLineIndentPt;
  double spaceBeforePt;
  double spaceAfterPt;
  int listLevel;
  bool pageBreakBefore;

  /// Paragraph bottom border (e.g. Word's Title style).
  int? bottomBorderColor;
  double bottomBorderWidthPt;
  double bottomBorderSpacePt;

  @override
  String get plainText => text;

  bool get isList => type == BlockType.bullet || type == BlockType.numbered;

  /// Resolves the effective character format at [offset], falling back to the
  /// paragraph base format.
  CharFormat formatAt(int offset) {
    for (final run in runs) {
      if (offset >= run.start && offset < run.end) return base.merge(run.format);
      if (offset == run.end && offset == text.length) return base.merge(run.format);
    }
    return base;
  }

  void normalize() {
    runs.sort((a, b) => a.start.compareTo(b.start));
    final cleaned = <StyleRun>[];
    for (final run in runs) {
      final start = run.start.clamp(0, text.length) as int;
      final end = run.end.clamp(0, text.length) as int;
      if (end <= start) continue;
      if (cleaned.isNotEmpty && cleaned.last.end == start && cleaned.last.format == run.format) {
        cleaned.last.end = end;
      } else {
        cleaned.add(StyleRun(start, end, run.format));
      }
    }
    runs = cleaned;
  }

  /// Applies [transform] to every run overlapping [start, end), splitting run
  /// boundaries as needed.
  void applyCharFormat(int start, int end, CharFormat Function(CharFormat) transform) {
    if (end <= start) return;
    normalize();
    runs = _fillGaps();
    final result = <StyleRun>[];
    for (final run in runs) {
      if (run.end <= start || run.start >= end) {
        result.add(run.copy());
        continue;
      }
      if (run.start < start) result.add(StyleRun(run.start, start, run.format));
      final overlapStart = math.max(run.start, start);
      final overlapEnd = math.min(run.end, end);
      result.add(StyleRun(overlapStart, overlapEnd, transform(run.format)));
      if (run.end > end) result.add(StyleRun(end, run.end, run.format));
    }
    runs = result;
    normalize();
  }

  /// Fills the gaps between runs with an *empty* (relative) format so a
  /// formatting command always has a run to split, even in a fresh paragraph.
  List<StyleRun> _fillGaps() {
    final result = <StyleRun>[];
    var cursor = 0;
    for (final run in runs) {
      if (run.start > cursor) result.add(StyleRun(cursor, run.start, CharFormat.empty));
      result.add(run);
      cursor = run.end;
    }
    if (cursor < text.length) result.add(StyleRun(cursor, text.length, CharFormat.empty));
    return result;
  }

  void clearCharFormats() {
    runs = <StyleRun>[];
  }

  @override
  Map<String, dynamic> toJson() => {
        't': 'p',
        'id': id,
        'x': text,
        'r': runs.map((e) => e.toJson()).toList(),
        'b': base.toJson(),
        'bt': type.index,
        'al': align,
        'lh': lineHeight,
        'il': indentLeftPt,
        'fl': firstLineIndentPt,
        'sb': spaceBeforePt,
        'sa': spaceAfterPt,
        'll': listLevel,
        'pb': pageBreakBefore ? 1 : 0,
        if (bottomBorderColor != null) 'bbc': bottomBorderColor,
        if (bottomBorderWidthPt != 0) 'bbw': bottomBorderWidthPt,
        if (bottomBorderSpacePt != 0) 'bbs': bottomBorderSpacePt,
      };

  static ParagraphBlock fromJson(Map<String, dynamic> json) {
    return ParagraphBlock(
      id: json['id'] as String,
      text: json['x'] as String? ?? '',
      runs: (json['r'] as List?)?.map((e) => StyleRun.fromJson(e as Map<String, dynamic>)).toList(),
      base: CharFormat.fromJson(json['b'] as Map<String, dynamic>?),
      type: BlockType.values[(json['bt'] as int?) ?? 0],
      align: (json['al'] as int?) ?? 0,
      lineHeight: (json['lh'] as num?)?.toDouble() ?? 1.5,
      indentLeftPt: (json['il'] as num?)?.toDouble() ?? 0,
      firstLineIndentPt: (json['fl'] as num?)?.toDouble() ?? 0,
      spaceBeforePt: (json['sb'] as num?)?.toDouble() ?? 0,
      spaceAfterPt: (json['sa'] as num?)?.toDouble() ?? 6,
      listLevel: (json['ll'] as int?) ?? 0,
      pageBreakBefore: json['pb'] == 1,
      bottomBorderColor: json['bbc'] as int?,
      bottomBorderWidthPt: (json['bbw'] as num?)?.toDouble() ?? 0,
      bottomBorderSpacePt: (json['bbs'] as num?)?.toDouble() ?? 0,
    );
  }

  ParagraphBlock copyWithId(String newId) {
    return ParagraphBlock(
      id: newId,
      text: text,
      runs: runs.map((e) => e.copy()).toList(),
      base: base,
      type: type,
      align: align,
      lineHeight: lineHeight,
      indentLeftPt: indentLeftPt,
      firstLineIndentPt: firstLineIndentPt,
      spaceBeforePt: spaceBeforePt,
      spaceAfterPt: spaceAfterPt,
      listLevel: listLevel,
      pageBreakBefore: pageBreakBefore,
      bottomBorderColor: bottomBorderColor,
      bottomBorderWidthPt: bottomBorderWidthPt,
      bottomBorderSpacePt: bottomBorderSpacePt,
    );
  }
}

class TableCellData {
  TableCellData({
    this.text = '',
    this.fill,
    this.color,
    this.bold = false,
    this.align = 0,
    this.colSpan = 1,
    this.rowSpan = 1,
    this.covered = false,
  });

  String text;

  /// Number of grid columns/rows this cell spans (merged cells).
  int colSpan;
  int rowSpan;

  /// True for the hidden placeholders of a vertical merge.
  bool covered;

  /// Cell background color (ARGB), null = default/white.
  int? fill;

  /// Text color (ARGB), null = document default.
  int? color;
  bool bold;

  /// 0 left, 1 center, 2 right.
  int align;

  Map<String, dynamic> toJson() => {
        'x': text,
        if (fill != null) 'f': fill,
        if (color != null) 'c': color,
        if (bold) 'b': 1,
        if (align != 0) 'al': align,
        if (colSpan != 1) 'cs': colSpan,
        if (rowSpan != 1) 'rs': rowSpan,
        if (covered) 'cv': 1,
      };

  static TableCellData fromJson(Map<String, dynamic> json) => TableCellData(
        text: json['x'] as String? ?? '',
        fill: json['f'] as int?,
        color: json['c'] as int?,
        bold: json['b'] == 1,
        align: (json['al'] as int?) ?? 0,
        colSpan: (json['cs'] as int?) ?? 1,
        rowSpan: (json['rs'] as int?) ?? 1,
        covered: json['cv'] == 1,
      );

  TableCellData copy() => TableCellData.fromJson(toJson());
}

/// Inline raster image (from word/media/*). Sizes are in CSS pixels at 96 dpi.
class ImageBlock extends DocBlock {
  ImageBlock({
    required String id,
    required this.bytes,
    required this.width,
    required this.height,
    this.name = '',
  }) : super(id);

  Uint8List bytes;
  double width;
  double height;
  String name;

  @override
  String get plainText => '';

  @override
  Map<String, dynamic> toJson() => {
        't': 'image',
        'id': id,
        'n': name,
        'w': width,
        'h': height,
        'd': base64Encode(bytes),
      };

  static ImageBlock fromJson(Map<String, dynamic> json) => ImageBlock(
        id: json['id'] as String,
        bytes: base64Decode(json['d'] as String? ?? ''),
        width: (json['w'] as num?)?.toDouble() ?? 200,
        height: (json['h'] as num?)?.toDouble() ?? 150,
        name: json['n'] as String? ?? '',
      );
}

class TableBlock extends DocBlock {
  TableBlock({
    required String id,
    List<List<TableCellData>>? rows,
    this.columnWidthsPt,
    this.headerRow = true,
    this.headerRowCount = 0,
  })  : rows = rows ?? <List<TableCellData>>[],
        super(id);

  List<List<TableCellData>> rows;

  /// Column widths in points; null means evenly distributed.
  List<double>? columnWidthsPt;
  bool headerRow;

  /// Number of leading rows marked as repeating table headers (w:tblHeader).
  int headerRowCount;

  @override
  String get plainText => rows.map((r) => r.map((c) => c.text).join('\t')).join('\n');

  @override
  Map<String, dynamic> toJson() => {
        't': 'table',
        'id': id,
        'rows': rows.map((r) => r.map((c) => c.toJson()).toList()).toList(),
        'w': columnWidthsPt,
        'hdr': headerRow ? 1 : 0,
        if (headerRowCount > 0) 'hrc': headerRowCount,
      };

  static TableBlock fromJson(Map<String, dynamic> json) {
    return TableBlock(
      id: json['id'] as String,
      rows: ((json['rows'] as List?) ?? const [])
          .map<List<TableCellData>>((r) => (r as List)
              .map<TableCellData>((c) => TableCellData.fromJson(c as Map<String, dynamic>))
              .toList())
          .toList(),
      columnWidthsPt: (json['w'] as List?)?.map((e) => (e as num).toDouble()).toList(),
      headerRow: json['hdr'] == 1,
      headerRowCount: (json['hrc'] as int?) ?? 0,
    );
  }
}

String newBlockId() => 'b${DateTime.now().microsecondsSinceEpoch}${_blockSeq++}';
int _blockSeq = 0;

class TextDocument extends OfficeDocument {
  TextDocument({
    String? id,
    String title = '无标题文档',
    List<DocBlock>? blocks,
    PageSetup? pageSetup,
    this.defaultFont = '宋体',
    this.defaultFontSize = 10.5,
    this.headerText = '',
    this.footerText = '',
    this.showPageNumber = true,
    this.headerAlign = 0,
    this.footerAlign = 0,
  })  : blocks = blocks ?? <DocBlock>[],
        _pageSetup = pageSetup ?? PageSetup(),
        super(kind: DocKind.text, id: id ?? nextDocumentId(), title: title);

  final List<DocBlock> blocks;
  PageSetup _pageSetup;
  String defaultFont;
  double defaultFontSize;
  String headerText;
  String footerText;
  bool showPageNumber;

  /// 0 left, 1 center, 2 right.
  int headerAlign;
  int footerAlign;

  @override
  PageSetup get pageSetup => _pageSetup;

  set pageSetup(PageSetup value) {
    _pageSetup = value;
    touch();
  }

  static TextDocument blank({String title = '无标题文档'}) {
    final doc = TextDocument(title: title);
    doc.blocks.add(ParagraphBlock(id: newBlockId()));
    return doc;
  }

  /// A small, believable sample used by the start centre.
  static TextDocument sample({String title = '项目方案'}) {
    final doc = TextDocument(title: title);
    doc.blocks.addAll([
      ParagraphBlock(
        id: newBlockId(),
        text: 'Folio Office 产品方案',
        type: BlockType.heading1,
        base: const CharFormat(fontSize: 22, bold: true),
        align: TextAlignKind.center,
        spaceAfterPt: 18,
      ),
      ParagraphBlock(
        id: newBlockId(),
        text: '一、概述',
        type: BlockType.heading2,
        base: const CharFormat(fontSize: 15, bold: true),
        spaceBeforePt: 10,
      ),
      ParagraphBlock(
        id: newBlockId(),
        text: 'Folio Office 是一套基于 Flutter 构建的跨平台办公套件，界面参照 WPS 的标签式功能区与多文档工作区，'
            '文件处理层则借鉴 LibreOffice 的过滤器架构与 Univer 的命令／撤销模型。',
      ),
      ParagraphBlock(
        id: newBlockId(),
        text: '核心能力包括：文字、表格、演示三大模块，支持 OOXML（docx / xlsx / pptx）双向读写，'
            '以及 CSV、TXT、HTML 等轻量格式的导入导出。',
      ),
      ParagraphBlock(
        id: newBlockId(),
        text: '二、设计原则',
        type: BlockType.heading2,
        base: const CharFormat(fontSize: 15, bold: true),
        spaceBeforePt: 10,
      ),
      ParagraphBlock(id: newBlockId(), text: '界面与文档模型解耦，同一份模型可被多个视图复用。', type: BlockType.bullet),
      ParagraphBlock(id: newBlockId(), text: '所有编辑操作经由统一的命令快照进入撤销栈。', type: BlockType.bullet),
      ParagraphBlock(id: newBlockId(), text: '过滤器只依赖包（OPC）与 XML，不依赖具体的渲染层。', type: BlockType.bullet),
      ParagraphBlock(
        id: newBlockId(),
        text: '注：本段用于演示引用样式，引用块会以左侧竖线与浅灰背景呈现。',
        type: BlockType.quote,
        base: const CharFormat(fontSize: 11, color: 0xFF5B6470),
        spaceBeforePt: 8,
      ),
    ]);
    return doc;
  }

  @override
  int get pageCount => _cachedPages > 0 ? _cachedPages : 1;
  int _cachedPages = 1;
  set cachedPages(int v) => _cachedPages = v;

  String get plainText => blocks.map((b) => b.plainText).join('\n');

  int get charCount => plainText.replaceAll(RegExp(r'\s'), '').length;

  int get wordCount {
    final text = plainText;
    final cjk = RegExp(r'[\u4e00-\u9fa5\u3040-\u30ff]').allMatches(text).length;
    final latin = RegExp(r"[A-Za-z0-9][A-Za-z0-9'\-]*").allMatches(text).length;
    return cjk + latin;
  }

  int get paragraphCount => blocks.whereType<ParagraphBlock>().where((b) => b.text.trim().isNotEmpty).length;

  @override
  String get statistics => '$wordCount 字 · ${blocks.length} 段';

  int indexOfBlock(String blockId) => blocks.indexWhere((b) => b.id == blockId);

  ParagraphBlock insertParagraphAfter(int index, {String text = ''}) {
    final current = index >= 0 && index < blocks.length ? blocks[index] : null;
    final block = ParagraphBlock(
      id: newBlockId(),
      text: text,
      base: current is ParagraphBlock && current.type.isHeading ? CharFormat.empty : (current is ParagraphBlock ? current.base : CharFormat.empty),
      type: current is ParagraphBlock && (current.type.isHeading || current.isList) ? BlockType.body : (current is ParagraphBlock ? current.type : BlockType.body),
      align: current is ParagraphBlock ? current.align : TextAlignKind.left,
      lineHeight: current is ParagraphBlock ? current.lineHeight : 1.5,
      spaceAfterPt: 6,
    );
    blocks.insert(index + 1, block);
    touch();
    return block;
  }

  void removeBlockAt(int index) {
    if (blocks.length <= 1 || index < 0 || index >= blocks.length) return;
    blocks.removeAt(index);
    touch();
  }

  void addBlock(DocBlock block, {int? index}) {
    blocks.insert(index ?? blocks.length, block);
    touch();
  }

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'text',
        'title': title,
        'font': defaultFont,
        'size': defaultFontSize,
        'header': headerText,
        'footer': footerText,
        'pageNumber': showPageNumber,
        'page': _pageSetup.toJson(),
        'blocks': blocks.map((b) => b.toJson()).toList(),
      };

  @override
  void applyJson(Map<String, dynamic> json) {
    title = json['title'] as String? ?? title;
    defaultFont = json['font'] as String? ?? defaultFont;
    defaultFontSize = (json['size'] as num?)?.toDouble() ?? defaultFontSize;
    headerText = json['header'] as String? ?? '';
    footerText = json['footer'] as String? ?? '';
    showPageNumber = json['pageNumber'] as bool? ?? true;
    _pageSetup = PageSetup.fromJson(json['page'] as Map<String, dynamic>?);
    blocks.clear();
    final raw = json['blocks'] as List? ?? const [];
    for (final item in raw) {
      blocks.add(DocBlock.fromJson(item as Map<String, dynamic>));
    }
    if (blocks.isEmpty) blocks.add(ParagraphBlock(id: newBlockId()));
  }
}

/// Converts a paragraph into `(start, end, format)` runs, densifying gaps so
/// that exporters never have to guess.
List<StyleRun> densifyRuns(ParagraphBlock block) {
  block.normalize();
  final result = <StyleRun>[];
  var cursor = 0;
  for (final run in block.runs) {
    if (run.start > cursor) {
      result.add(StyleRun(cursor, run.start, block.base));
    }
    result.add(StyleRun(run.start, run.end, block.base.merge(run.format)));
    cursor = run.end;
  }
  if (cursor < block.text.length) {
    result.add(StyleRun(cursor, block.text.length, block.base));
  }
  return result;
}
