import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../core/document.dart';
import '../../core/units.dart';

enum ShapeKind { rectangle, roundRect, ellipse, line, text }

enum SlideLayout { titleSlide, titleContent, sectionHeader, twoContent, titleOnly, blank }

extension SlideLayoutX on SlideLayout {
  String get label {
    switch (this) {
      case SlideLayout.titleSlide:
        return '标题幻灯片';
      case SlideLayout.titleContent:
        return '标题和内容';
      case SlideLayout.sectionHeader:
        return '节标题';
      case SlideLayout.twoContent:
        return '两栏内容';
      case SlideLayout.titleOnly:
        return '仅标题';
      case SlideLayout.blank:
        return '空白';
    }
  }
}

/// One formatted run inside a presentation paragraph.
class SlideTextRun {
  SlideTextRun({
    required this.text,
    this.fontSize = 20,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.color = 0xFF202124,
    this.fontFamily,
  });

  String text;
  double fontSize;
  bool bold;
  bool italic;
  bool underline;
  int color;
  String? fontFamily;

  Map<String, dynamic> toJson() => {
        't': text,
        'fs': fontSize,
        if (bold) 'b': 1,
        if (italic) 'i': 1,
        if (underline) 'u': 1,
        'c': color,
        if (fontFamily != null) 'ff': fontFamily,
      };

  static SlideTextRun fromJson(Map<String, dynamic> j) => SlideTextRun(
        text: j['t'] as String? ?? '',
        fontSize: (j['fs'] as num?)?.toDouble() ?? 20,
        bold: j['b'] == 1,
        italic: j['i'] == 1,
        underline: j['u'] == 1,
        color: (j['c'] as int?) ?? 0xFF202124,
        fontFamily: j['ff'] as String?,
      );

  SlideTextRun copy() => SlideTextRun.fromJson(toJson());
}

/// A presentation paragraph with its own alignment, indent, bullet and spacing.
class SlideTextParagraph {
  SlideTextParagraph({
    List<SlideTextRun>? runs,
    this.align = 0,
    this.level = 0,
    this.bullet = false,
    this.bulletChar = '•',
    this.indent = 0,
    this.spaceBefore = 0,
    this.spaceAfter = 0,
    this.lineSpacing = 1,
  }) : runs = runs ?? <SlideTextRun>[];

  final List<SlideTextRun> runs;

  /// 0 left, 1 center, 2 right, 3 justify.
  int align;
  int level;
  bool bullet;
  String bulletChar;

  /// Left indent in slide pixels (already converted from EMU).
  double indent;

  /// Paragraph spacing in points.
  double spaceBefore;
  double spaceAfter;

  /// Line height multiplier.
  double lineSpacing;

  String get text => runs.map((r) => r.text).join();

  Map<String, dynamic> toJson() => {
        'runs': runs.map((r) => r.toJson()).toList(),
        'al': align,
        'lv': level,
        if (bullet) 'bu': 1,
        'bc': bulletChar,
        'ind': indent,
        'sb': spaceBefore,
        'sa': spaceAfter,
        'ls': lineSpacing,
      };

  static SlideTextParagraph fromJson(Map<String, dynamic> j) => SlideTextParagraph(
        runs: ((j['runs'] as List?) ?? const [])
            .map((r) => SlideTextRun.fromJson(r as Map<String, dynamic>))
            .toList(),
        align: (j['al'] as int?) ?? 0,
        level: (j['lv'] as int?) ?? 0,
        bullet: j['bu'] == 1,
        bulletChar: j['bc'] as String? ?? '•',
        indent: (j['ind'] as num?)?.toDouble() ?? 0,
        spaceBefore: (j['sb'] as num?)?.toDouble() ?? 0,
        spaceAfter: (j['sa'] as num?)?.toDouble() ?? 0,
        lineSpacing: (j['ls'] as num?)?.toDouble() ?? 1,
      );

  SlideTextParagraph copy() => SlideTextParagraph.fromJson(toJson());
}

class SlideShape {
  SlideShape({
    required this.id,
    required this.kind,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.text = '',
    this.fontFamily = '微软雅黑',
    this.fontSize = 20,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.color = 0xFF202124,
    this.align = 0,
    this.anchor = 0,
    this.fill,
    this.lineColor,
    this.lineWidth = 1,
    this.cornerRadius = 12,
    this.bullet = false,
    this.lineSpacing = 1.3,
    this.paragraphs,
    this.gradientColors,
    this.gradientStops,
    this.gradientAngle = 0,
    this.shadowColor,
    this.shadowBlur = 0,
    this.shadowDx = 0,
    this.shadowDy = 0,
    this.rotation = 0,
  });

  final String id;
  ShapeKind kind;
  double x;
  double y;
  double width;
  double height;
  String text;
  String fontFamily;
  double fontSize;
  bool bold;
  bool italic;
  bool underline;
  int color;

  /// 0 left, 1 center, 2 right, 3 justify.
  int align;

  /// 0 middle, 1 top, 2 bottom.
  int anchor;
  int? fill;
  int? lineColor;
  double lineWidth;
  double cornerRadius;
  bool bullet;
  double lineSpacing;

  /// Rich paragraphs imported from OOXML. When null the single-run fields
  /// above are used (app-created shapes and simple text boxes).
  List<SlideTextParagraph>? paragraphs;

  /// Linear gradient fill (overrides [fill] when non-null).
  List<int>? gradientColors;
  List<double>? gradientStops;
  double gradientAngle;

  /// Outer shadow (ARGB color with alpha; null = none).
  int? shadowColor;
  double shadowBlur;
  double shadowDx;
  double shadowDy;

  /// Rotation in degrees (clockwise).
  double rotation;

  SlideShape copy({String? id}) => SlideShape(
        id: id ?? this.id,
        kind: kind,
        x: x,
        y: y,
        width: width,
        height: height,
        text: text,
        fontFamily: fontFamily,
        fontSize: fontSize,
        bold: bold,
        italic: italic,
        underline: underline,
        color: color,
        align: align,
        anchor: anchor,
        fill: fill,
        lineColor: lineColor,
        lineWidth: lineWidth,
        cornerRadius: cornerRadius,
        bullet: bullet,
        lineSpacing: lineSpacing,
        paragraphs: paragraphs?.map((p) => p.copy()).toList(),
        gradientColors: gradientColors?.toList(),
        gradientStops: gradientStops?.toList(),
        gradientAngle: gradientAngle,
        shadowColor: shadowColor,
        shadowBlur: shadowBlur,
        shadowDx: shadowDx,
        shadowDy: shadowDy,
        rotation: rotation,
      );

  bool get isEmptyText => text.trim().isEmpty;

  Map<String, dynamic> toJson() => {
        'id': id,
        'k': kind.index,
        'x': x,
        'y': y,
        'w': width,
        'h': height,
        't': text,
        'ff': fontFamily,
        'fs': fontSize,
        'b': bold ? 1 : 0,
        'i': italic ? 1 : 0,
        'u': underline ? 1 : 0,
        'c': color,
        'al': align,
        'an': anchor,
        'f': fill,
        'l': lineColor,
        'lw': lineWidth,
        'cr': cornerRadius,
        'bu': bullet ? 1 : 0,
        'ls': lineSpacing,
        if (paragraphs != null) 'ps': paragraphs!.map((p) => p.toJson()).toList(),
        if (gradientColors != null) 'gc': gradientColors,
        if (gradientStops != null) 'gs': gradientStops,
        if (gradientAngle != 0) 'ga': gradientAngle,
        if (shadowColor != null) 'shc': shadowColor,
        if (shadowBlur != 0) 'shb': shadowBlur,
        if (shadowDx != 0) 'shx': shadowDx,
        if (shadowDy != 0) 'shy': shadowDy,
        if (rotation != 0) 'rot': rotation,
      };

  static SlideShape fromJson(Map<String, dynamic> j) => SlideShape(
        id: j['id'] as String,
        kind: ShapeKind.values[(j['k'] as int?) ?? 0],
        x: (j['x'] as num).toDouble(),
        y: (j['y'] as num).toDouble(),
        width: (j['w'] as num).toDouble(),
        height: (j['h'] as num).toDouble(),
        text: j['t'] as String? ?? '',
        fontFamily: j['ff'] as String? ?? '微软雅黑',
        fontSize: (j['fs'] as num?)?.toDouble() ?? 20,
        bold: j['b'] == 1,
        italic: j['i'] == 1,
        underline: j['u'] == 1,
        color: (j['c'] as int?) ?? 0xFF202124,
        align: (j['al'] as int?) ?? 0,
        anchor: (j['an'] as int?) ?? 0,
        fill: j['f'] as int?,
        lineColor: j['l'] as int?,
        lineWidth: (j['lw'] as num?)?.toDouble() ?? 1,
        cornerRadius: (j['cr'] as num?)?.toDouble() ?? 12,
        bullet: j['bu'] == 1,
        lineSpacing: (j['ls'] as num?)?.toDouble() ?? 1.3,
        paragraphs: (j['ps'] as List?)
            ?.map((p) => SlideTextParagraph.fromJson(p as Map<String, dynamic>))
            .toList(),
        gradientColors: (j['gc'] as List?)?.map((e) => (e as num).toInt()).toList(),
        gradientStops: (j['gs'] as List?)?.map((e) => (e as num).toDouble()).toList(),
        gradientAngle: (j['ga'] as num?)?.toDouble() ?? 0,
        shadowColor: j['shc'] as int?,
        shadowBlur: (j['shb'] as num?)?.toDouble() ?? 0,
        shadowDx: (j['shx'] as num?)?.toDouble() ?? 0,
        shadowDy: (j['shy'] as num?)?.toDouble() ?? 0,
        rotation: (j['rot'] as num?)?.toDouble() ?? 0,
      );
}

class SlideChartSeries {
  SlideChartSeries({
    this.name = '',
    List<double>? values,
    this.color,
  }) : values = values ?? <double>[];

  String name;
  List<double> values;
  int? color;

  Map<String, dynamic> toJson() => {
        'n': name,
        'v': values,
        if (color != null) 'c': color,
      };

  static SlideChartSeries fromJson(Map<String, dynamic> j) => SlideChartSeries(
        name: j['n'] as String? ?? '',
        values: ((j['v'] as List?) ?? const [])
            .map((e) => (e as num).toDouble())
            .toList(),
        color: j['c'] as int?,
      );

  SlideChartSeries clone() => SlideChartSeries.fromJson(toJson());
}

/// Chart imported from a `c:chart` part, rendered from its cached values.
class SlideChart {
  SlideChart({
    required this.id,
    required this.type,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.title = '',
    List<String>? categories,
    List<SlideChartSeries>? series,
    this.legend = true,
    this.pieColors,
  })  : categories = categories ?? <String>[],
        series = series ?? <SlideChartSeries>[];

  final String id;

  /// column / bar / line / pie.
  String type;
  double x;
  double y;
  double width;
  double height;
  String title;
  List<String> categories;
  List<SlideChartSeries> series;
  bool legend;

  /// Per-slice color overrides for pie charts.
  Map<int, int>? pieColors;

  Map<String, dynamic> toJson() => {
        'id': id,
        'ty': type,
        'x': x,
        'y': y,
        'w': width,
        'h': height,
        'ti': title,
        'cat': categories,
        'ser': series.map((e) => e.toJson()).toList(),
        if (!legend) 'lg': 0,
        if (pieColors != null) 'pc': pieColors!.map((k, v) => MapEntry('$k', v)),
      };

  static SlideChart fromJson(Map<String, dynamic> j) => SlideChart(
        id: j['id'] as String,
        type: j['ty'] as String? ?? 'column',
        x: (j['x'] as num).toDouble(),
        y: (j['y'] as num).toDouble(),
        width: (j['w'] as num).toDouble(),
        height: (j['h'] as num).toDouble(),
        title: j['ti'] as String? ?? '',
        categories: ((j['cat'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        series: ((j['ser'] as List?) ?? const [])
            .map((e) => SlideChartSeries.fromJson(e as Map<String, dynamic>))
            .toList(),
        legend: j['lg'] != 0,
        pieColors: (j['pc'] as Map?)?.map((k, v) => MapEntry(int.parse(k.toString()), v as int)),
      );

  SlideChart clone() => SlideChart.fromJson(toJson());
}

String newShapeId() => 'sp${DateTime.now().microsecondsSinceEpoch}${_shapeSeq++}';
int _shapeSeq = 0;
/// Raster picture placed on a slide (decoded from ppt/media/*).
class SlideImage {
  SlideImage({
    required this.id,
    required this.bytes,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  final String id;
  Uint8List bytes;
  double x;
  double y;
  double width;
  double height;

  Map<String, dynamic> toJson() => {
        'id': id,
        'x': x,
        'y': y,
        'w': width,
        'h': height,
        'b': base64Encode(bytes),
      };

  static SlideImage fromJson(Map<String, dynamic> j) => SlideImage(
        id: j['id'] as String,
        bytes: base64Decode(j['b'] as String? ?? ''),
        x: (j['x'] as num).toDouble(),
        y: (j['y'] as num).toDouble(),
        width: (j['w'] as num).toDouble(),
        height: (j['h'] as num).toDouble(),
      );
}

class SlideTableCell {
  SlideTableCell({
    this.text = '',
    this.fill,
    this.color,
    this.fontSize = 14,
    this.bold = false,
    this.align = 0,
  });

  String text;
  int? fill;
  int? color;
  double fontSize;
  bool bold;

  /// 0 left, 1 center, 2 right.
  int align;

  Map<String, dynamic> toJson() => {
        't': text,
        if (fill != null) 'f': fill,
        if (color != null) 'c': color,
        'fs': fontSize,
        if (bold) 'b': 1,
        'al': align,
      };

  static SlideTableCell fromJson(Map<String, dynamic> j) => SlideTableCell(
        text: j['t'] as String? ?? '',
        fill: j['f'] as int?,
        color: j['c'] as int?,
        fontSize: (j['fs'] as num?)?.toDouble() ?? 14,
        bold: j['b'] == 1,
        align: (j['al'] as int?) ?? 0,
      );

  SlideTableCell clone() => SlideTableCell.fromJson(toJson());
}

/// Table imported from a `p:graphicFrame/a:tbl` element.
class SlideTable {
  SlideTable({
    required this.id,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.columnWidths,
    required this.rows,
  });

  final String id;
  double x;
  double y;
  double width;
  double height;
  List<double> columnWidths;
  List<List<SlideTableCell>> rows;

  Map<String, dynamic> toJson() => {
        'id': id,
        'x': x,
        'y': y,
        'w': width,
        'h': height,
        'cw': columnWidths,
        'rows': rows.map((r) => r.map((c) => c.toJson()).toList()).toList(),
      };

  static SlideTable fromJson(Map<String, dynamic> j) => SlideTable(
        id: j['id'] as String,
        x: (j['x'] as num).toDouble(),
        y: (j['y'] as num).toDouble(),
        width: (j['w'] as num).toDouble(),
        height: (j['h'] as num).toDouble(),
        columnWidths: (j['cw'] as List? ?? const []).map((e) => (e as num).toDouble()).toList(),
        rows: ((j['rows'] as List?) ?? const [])
            .map<List<SlideTableCell>>((r) => (r as List)
                .map<SlideTableCell>((c) => SlideTableCell.fromJson(c as Map<String, dynamic>))
                .toList())
            .toList(),
      );

  SlideTable clone() => SlideTable.fromJson(toJson());
}


class Slide {
  Slide({
    required this.id,
    required this.layout,
    List<SlideShape>? shapes,
    List<SlideImage>? images,
    List<SlideTable>? tables,
    List<SlideChart>? charts,
    this.background = 0xFFFFFFFF,
    this.backgroundColors,
    this.backgroundStops,
    this.backgroundAngle = 0,
    this.notes = '',
  })  : shapes = shapes ?? <SlideShape>[],
        images = images ?? <SlideImage>[],
        tables = tables ?? <SlideTable>[],
        charts = charts ?? <SlideChart>[];

  final String id;
  SlideLayout layout;
  final List<SlideShape> shapes;
  final List<SlideImage> images;
  final List<SlideTable> tables;
  final List<SlideChart> charts;
  int background;

  /// Optional linear gradient background (overrides [background]).
  List<int>? backgroundColors;
  List<double>? backgroundStops;
  double backgroundAngle;
  String notes;

  SlideShape? shapeById(String id) {
    for (final s in shapes) {
      if (s.id == id) return s;
    }
    return null;
  }

  String get titleText {
    for (final s in shapes) {
      if (s.text.trim().isNotEmpty && (s.fontSize >= 28 || s.kind == ShapeKind.text)) return s.text.split('\n').first;
    }
    return shapes.isNotEmpty ? shapes.first.text.split('\n').first : '';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'layout': layout.index,
        'bg': background,
        if (backgroundColors != null) 'bgc': backgroundColors,
        if (backgroundStops != null) 'bgs': backgroundStops,
        if (backgroundAngle != 0) 'bga': backgroundAngle,
        'notes': notes,
        'shapes': shapes.map((s) => s.toJson()).toList(),
        if (images.isNotEmpty) 'imgs': images.map((i) => i.toJson()).toList(),
        if (tables.isNotEmpty) 'tbls': tables.map((t) => t.toJson()).toList(),
        if (charts.isNotEmpty) 'charts': charts.map((c) => c.toJson()).toList(),
      };

  static Slide fromJson(Map<String, dynamic> j) => Slide(
        id: j['id'] as String,
        layout: SlideLayout.values[(j['layout'] as int?) ?? 0],
        background: (j['bg'] as int?) ?? 0xFFFFFFFF,
        backgroundColors: (j['bgc'] as List?)?.map((e) => (e as num).toInt()).toList(),
        backgroundStops: (j['bgs'] as List?)?.map((e) => (e as num).toDouble()).toList(),
        backgroundAngle: (j['bga'] as num?)?.toDouble() ?? 0,
        notes: j['notes'] as String? ?? '',
        shapes: (j['shapes'] as List? ?? const [])
            .map((s) => SlideShape.fromJson(s as Map<String, dynamic>))
            .toList(),
        images: ((j['imgs'] as List?) ?? const [])
            .map((i) => SlideImage.fromJson(i as Map<String, dynamic>))
            .toList(),
        tables: ((j['tbls'] as List?) ?? const [])
            .map((t) => SlideTable.fromJson(t as Map<String, dynamic>))
            .toList(),
        charts: ((j['charts'] as List?) ?? const [])
            .map((c) => SlideChart.fromJson(c as Map<String, dynamic>))
            .toList(),
      );

  Slide clone() => Slide.fromJson(toJson());
}

class Presentation extends OfficeDocument {
  Presentation({
    String? id,
    String title = '无标题演示文稿',
    List<Slide>? slides,
    this.width = 1280,
    this.height = 720,
    this.accent = 0xFF1B6FF3,
  })  : slides = slides ?? <Slide>[],
        super(kind: DocKind.slide, id: id ?? nextDocumentId(), title: title);

  final List<Slide> slides;

  /// Slide canvas size in logical pixels (16:9 by default).
  double width;
  double height;
  int accent;

  int selectedIndex = 0;

  static const List<int> palette = [
    0xFF1B6FF3,
    0xFF13A05A,
    0xFFF2994A,
    0xFFEB5757,
    0xFF9B51E0,
    0xFF2D9CDB,
    0xFF56CCF2,
    0xFF6B7280,
  ];

  Slide get activeSlide => slides[selectedIndex.clamp(0, slides.length - 1) as int];

  static Presentation blank({String title = '无标题演示文稿'}) {
    final p = Presentation(title: title);
    p.slides.add(p._buildSlide(SlideLayout.titleSlide, 0));
    return p;
  }

  static Presentation sample({String title = '产品发布'}) {
    final p = Presentation(title: title);
    p.slides.addAll([
      p._buildSlide(SlideLayout.titleSlide, 0),
      p._buildSlide(SlideLayout.titleContent, 1),
      p._buildSlide(SlideLayout.twoContent, 2),
      p._buildSlide(SlideLayout.sectionHeader, 3),
    ]);
    // Fill the samples with believable copy.
    final s0 = p.slides[0];
    s0.shapes[0].text = 'Folio Office';
    s0.shapes[1].text = 'Flutter 构建的跨平台办公套件\nWPS 风格界面 · LibreOffice 式过滤器';
    s0.shapes[0].fontSize = 54;
    s0.shapes[0].color = 0xFF10233F;
    s0.shapes[1].color = 0xFF5B6470;

    final s1 = p.slides[1];
    s1.shapes[0].text = '核心模块';
    s1.shapes[1].text = '文字：分页文档模型，支持标题、列表、引用与段落格式\n'
        '表格：公式引擎、单元格样式、合并与冻结窗格\n'
        '演示：形状与文本排版，支持幻灯片放映';

    final s2 = p.slides[2];
    s2.shapes[0].text = '文件格式支持';
    s2.shapes[1].text = '• .docx / .xlsx / .pptx 双向读写\n• .csv / .txt 纯文本导入导出\n• .html 富文本导出';
    s2.shapes[2].text = '架构特点\n• 统一的包（OPC）解析层\n• 快照式撤销栈\n• 与渲染层解耦的文档模型';

    final s3 = p.slides[3];
    s3.shapes[0].text = '开始使用';
    s3.shapes[1].text = '从起始页新建，或直接打开现有 OOXML 文件';
    return p;
  }

  Slide _buildSlide(SlideLayout layout, int index) {
    final slide = Slide(id: 'sl${DateTime.now().microsecondsSinceEpoch}$index', layout: layout);
    switch (layout) {
      case SlideLayout.titleSlide:
        slide.shapes.add(SlideShape(
          id: newShapeId(),
          kind: ShapeKind.text,
          x: width * 0.1,
          y: height * 0.3,
          width: width * 0.8,
          height: 110,
          text: '单击此处添加标题',
          fontSize: 48,
          bold: true,
          align: 1,
          anchor: 2,
          color: 0xFFA9B2C0,
        ));
        slide.shapes.add(SlideShape(
          id: newShapeId(),
          kind: ShapeKind.text,
          x: width * 0.1,
          y: height * 0.48,
          width: width * 0.8,
          height: 90,
          text: '单击此处添加副标题',
          fontSize: 20,
          align: 1,
          anchor: 1,
          color: 0xFFBBC3CE,
        ));
        break;
      case SlideLayout.titleContent:
        slide.shapes.add(_titleShape('单击此处添加标题'));
        slide.shapes.add(SlideShape(
          id: newShapeId(),
          kind: ShapeKind.text,
          x: width * 0.09,
          y: height * 0.24,
          width: width * 0.82,
          height: height * 0.62,
          fontSize: 22,
          bullet: true,
          lineSpacing: 1.7,
          color: 0xFF2B3542,
        ));
        break;
      case SlideLayout.sectionHeader:
        slide.shapes.add(SlideShape(
          id: newShapeId(),
          kind: ShapeKind.text,
          x: width * 0.1,
          y: height * 0.35,
          width: width * 0.8,
          height: 80,
          text: '章节标题',
          fontSize: 40,
          bold: true,
          align: 1,
          color: 0xFF10233F,
        ));
        slide.shapes.add(SlideShape(
          id: newShapeId(),
          kind: ShapeKind.text,
          x: width * 0.1,
          y: height * 0.5,
          width: width * 0.8,
          height: 60,
          text: '章节说明文字',
          fontSize: 18,
          align: 1,
          color: 0xFF6B7280,
        ));
        break;
      case SlideLayout.twoContent:
        slide.shapes.add(_titleShape('两个内容占位符'));
        slide.shapes.add(SlideShape(
          id: newShapeId(),
          kind: ShapeKind.text,
          x: width * 0.07,
          y: height * 0.26,
          width: width * 0.41,
          height: height * 0.6,
          fontSize: 20,
          bullet: true,
          lineSpacing: 1.6,
          fill: 0xFFF4F7FC,
          color: 0xFF2B3542,
        ));
        slide.shapes.add(SlideShape(
          id: newShapeId(),
          kind: ShapeKind.text,
          x: width * 0.52,
          y: height * 0.26,
          width: width * 0.41,
          height: height * 0.6,
          fontSize: 20,
          bullet: true,
          lineSpacing: 1.6,
          fill: 0xFFF4F7FC,
          color: 0xFF2B3542,
        ));
        break;
      case SlideLayout.titleOnly:
        slide.shapes.add(_titleShape('单击此处添加标题'));
        break;
      case SlideLayout.blank:
        break;
    }
    return slide;
  }

  SlideShape _titleShape(String text) => SlideShape(
        id: newShapeId(),
        kind: ShapeKind.text,
        x: width * 0.07,
        y: height * 0.08,
        width: width * 0.86,
        height: 88,
        text: text,
        fontSize: 34,
        bold: true,
        color: 0xFF10233F,
      );

  void addSlide(SlideLayout layout) {
    final slide = _buildSlide(layout, slides.length);
    slides.insert(math.min(selectedIndex + 1, slides.length), slide);
    selectedIndex = math.min(selectedIndex + 1, slides.length - 1);
    touch();
  }

  void duplicateSlide() {
    final copy = activeSlide.clone();
    final newSlide = Slide(
      id: 'sl${DateTime.now().microsecondsSinceEpoch}',
      layout: copy.layout,
      background: copy.background,
      notes: copy.notes,
      shapes: copy.shapes.map((s) => s.copy(id: newShapeId())).toList(),
    );
    slides.insert(selectedIndex + 1, newSlide);
    selectedIndex = selectedIndex + 1;
    touch();
  }

  void deleteSlide(int index) {
    if (slides.length <= 1) return;
    slides.removeAt(index);
    selectedIndex = selectedIndex.clamp(0, slides.length - 1) as int;
    touch();
  }

  void moveSlide(int from, int to) {
    if (from < 0 || from >= slides.length) return;
    final slide = slides.removeAt(from);
    final target = to.clamp(0, slides.length) as int;
    slides.insert(target, slide);
    selectedIndex = target;
    touch();
  }

  @override
  int get pageCount => slides.length;

  @override
  String get statistics => '第 ${selectedIndex + 1} 张，共 ${slides.length} 张';

  @override
  PageSetup get pageSetup => PageSetup()..paper = PaperSize.letter;

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'slide',
        'title': title,
        'w': width,
        'h': height,
        'accent': accent,
        'selected': selectedIndex,
        'slides': slides.map((s) => s.toJson()).toList(),
      };

  @override
  void applyJson(Map<String, dynamic> json) {
    title = json['title'] as String? ?? title;
    width = (json['w'] as num?)?.toDouble() ?? width;
    height = (json['h'] as num?)?.toDouble() ?? height;
    accent = (json['accent'] as int?) ?? accent;
    slides.clear();
    for (final s in (json['slides'] as List? ?? const [])) {
      slides.add(Slide.fromJson(s as Map<String, dynamic>));
    }
    if (slides.isEmpty) slides.add(_buildSlide(SlideLayout.blank, 0));
    selectedIndex = ((json['selected'] as int?) ?? 0).clamp(0, slides.length - 1) as int;
  }
}
