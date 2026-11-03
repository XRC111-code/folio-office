import 'dart:math' as math;

import '../../core/document.dart';
import 'formula/formula_engine.dart';

/// Number format presets (a pragmatic subset of what LibreOffice calls
/// "number formats" and Excel calls `numFmtId`).
class NumFmt {
  static const general = 0;
  static const number = 1; // 0.00
  static const integer = 2; // #,##0
  static const currency = 3; // ¥#,##0.00
  static const accounting = 4; // ￥ #,##0.00
  static const percent = 5; // 0.00%
  static const date = 6; // yyyy-mm-dd
  static const time = 7; // hh:mm:ss
  static const scientific = 8; // 0.00E+00
  static const text = 9;

  static const labels = <String>[
    '常规',
    '数值 (0.00)',
    '整数 (1,234)',
    '货币 (¥1,234.00)',
    '会计 (￥1,234.00)',
    '百分比',
    '日期',
    '时间',
    '科学计数',
    '文本',
  ];
}

class CellStyle {
  const CellStyle({
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.fontFamily,
    this.fontSize,
    this.color,
    this.fill,
    this.align = 0,
    this.verticalAlign = 0,
    this.wrap = false,
    this.numFmt = NumFmt.general,
    this.borderFlags = 0,
    this.borderColor,
    this.indent = 0,
  });

  final bool bold;
  final bool italic;
  final bool underline;
  final bool strike;
  final String? fontFamily;
  final double? fontSize;
  final int? color;
  final int? fill;

  /// 0 = left, 1 = center, 2 = right.
  final int align;

  /// 0 = middle, 1 = top, 2 = bottom.
  final int verticalAlign;
  final bool wrap;
  final int numFmt;

  /// Bit 0 top, 1 right, 2 bottom, 3 left.
  final int borderFlags;
  final int? borderColor;
  final int indent;

  static const CellStyle empty = CellStyle();

  bool get hasBorder => borderFlags != 0;

  CellStyle copyWith({
    bool? bold,
    bool? italic,
    bool? underline,
    bool? strike,
    String? fontFamily,
    double? fontSize,
    int? color,
    int? fill,
    bool clearFill = false,
    bool clearColor = false,
    int? align,
    int? verticalAlign,
    bool? wrap,
    int? numFmt,
    int? borderFlags,
    int? borderColor,
    int? indent,
  }) {
    return CellStyle(
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      underline: underline ?? this.underline,
      strike: strike ?? this.strike,
      fontFamily: fontFamily ?? this.fontFamily,
      fontSize: fontSize ?? this.fontSize,
      color: clearColor ? null : (color ?? this.color),
      fill: clearFill ? null : (fill ?? this.fill),
      align: align ?? this.align,
      verticalAlign: verticalAlign ?? this.verticalAlign,
      wrap: wrap ?? this.wrap,
      numFmt: numFmt ?? this.numFmt,
      borderFlags: borderFlags ?? this.borderFlags,
      borderColor: borderColor ?? this.borderColor,
      indent: indent ?? this.indent,
    );
  }

  Map<String, dynamic> toJson() => {
        if (bold) 'b': 1,
        if (italic) 'i': 1,
        if (underline) 'u': 1,
        if (strike) 'st': 1,
        if (fontFamily != null) 'ff': fontFamily,
        if (fontSize != null) 'fs': fontSize,
        if (color != null) 'c': color,
        if (fill != null) 'f': fill,
        if (align != 0) 'a': align,
        if (verticalAlign != 0) 'va': verticalAlign,
        if (wrap) 'w': 1,
        if (numFmt != 0) 'n': numFmt,
        if (borderFlags != 0) 'bd': borderFlags,
        if (borderColor != null) 'bc': borderColor,
        if (indent != 0) 'ind': indent,
      };

  static CellStyle fromJson(Map<String, dynamic>? json) {
    if (json == null) return empty;
    return CellStyle(
      bold: json['b'] == 1,
      italic: json['i'] == 1,
      underline: json['u'] == 1,
      strike: json['st'] == 1,
      fontFamily: json['ff'] as String?,
      fontSize: (json['fs'] as num?)?.toDouble(),
      color: json['c'] as int?,
      fill: json['f'] as int?,
      align: (json['a'] as int?) ?? 0,
      verticalAlign: (json['va'] as int?) ?? 0,
      wrap: json['w'] == 1,
      numFmt: (json['n'] as int?) ?? 0,
      borderFlags: (json['bd'] as int?) ?? 0,
      borderColor: json['bc'] as int?,
      indent: (json['ind'] as int?) ?? 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CellStyle &&
      other.bold == bold &&
      other.italic == italic &&
      other.underline == underline &&
      other.strike == strike &&
      other.fontFamily == fontFamily &&
      other.fontSize == fontSize &&
      other.color == color &&
      other.fill == fill &&
      other.align == align &&
      other.verticalAlign == verticalAlign &&
      other.wrap == wrap &&
      other.numFmt == numFmt &&
      other.borderFlags == borderFlags &&
      other.borderColor == borderColor &&
      other.indent == indent;

  @override
  int get hashCode => Object.hash(bold, italic, underline, strike, color, fill, align, numFmt, borderFlags);
}

class Cell {
  Cell({this.text = '', this.style = CellStyle.empty});

  /// What the user typed (kept verbatim so formulas survive a round-trip).
  String text;
  CellStyle style;

  /// Computed value, refreshed by [Workbook.recalculate].
  Object? value;

  bool get isFormula => text.startsWith('=');

  String get formula => isFormula ? text.substring(1) : '';

  Cell copy() {
    final c = Cell(text: text, style: style);
    c.value = value;
    return c;
  }

  Map<String, dynamic> toJson() => {
        if (text.isNotEmpty) 't': text,
        if (style != CellStyle.empty) 's': style.toJson(),
      };

  static Cell fromJson(Map<String, dynamic>? json) {
    if (json == null) return Cell();
    return Cell(
      text: json['t'] as String? ?? '',
      style: CellStyle.fromJson(json['s'] as Map<String, dynamic>?),
    );
  }
}

class MergeRange {
  MergeRange(this.col1, this.row1, this.col2, this.row2);

  int col1, row1, col2, row2;

  bool contains(int c, int r) => c >= col1 && c <= col2 && r >= row1 && r <= row2;

  bool intersects(MergeRange other) =>
      !(other.col2 < col1 || other.col1 > col2 || other.row2 < row1 || other.row1 > row2);

  Map<String, dynamic> toJson() => {'c1': col1, 'r1': row1, 'c2': col2, 'r2': row2};

  static MergeRange fromJson(Map<String, dynamic> j) =>
      MergeRange((j['c1'] as num).toInt(), (j['r1'] as num).toInt(), (j['c2'] as num).toInt(), (j['r2'] as num).toInt());
}

/// A1 notation helpers.
class CellRef {
  static String columnName(int col) {
    var c = col;
    final buffer = StringBuffer();
    while (c >= 0) {
      buffer.write(String.fromCharCode(65 + (c % 26)));
      c = c ~/ 26 - 1;
    }
    return String.fromCharCodes(buffer.toString().codeUnits.reversed);
  }

  static int columnIndex(String name) {
    var result = 0;
    for (var i = 0; i < name.length; i++) {
      result = result * 26 + (name.codeUnitAt(i) - 64);
    }
    return result - 1;
  }

  static String encode(int col, int row) => '${columnName(col)}${row + 1}';

  static List<int>? decode(String ref) {
    final match = RegExp(r'^\$?([A-Za-z]{1,3})\$?(\d+)$').firstMatch(ref.trim());
    if (match == null) return null;
    final col = columnIndex(match.group(1)!.toUpperCase());
    final row = int.parse(match.group(2)!) - 1;
    if (row < 0) return null;
    return [col, row];
  }
}

class Sheet {
  Sheet({
    required this.id,
    required this.name,
    this.rowCount = 200,
    this.colCount = 26,
  });

  String id;
  String name;
  int rowCount;
  int colCount;

  /// row -> col -> cell. Sparse storage keeps large sheets cheap and makes the
  /// serialised form compact (same idea as Univer's sparse cell matrix).
  final Map<int, Map<int, Cell>> cells = {};

  final Map<int, double> colWidths = {};
  final Map<int, double> rowHeights = {};

  final List<MergeRange> merges = [];

  int frozenRows = 0;
  int frozenCols = 0;
  int tabColor = 0xFF2B7FF3;

  static const double defaultColWidth = 88;
  static const double defaultRowHeight = 24;

  Cell? cellOrNull(int col, int row) => cells[row]?[col];

  Cell cell(int col, int row, {bool create = true}) {
    final rowMap = cells.putIfAbsent(row, () => <int, Cell>{});
    final existing = rowMap[col];
    if (existing != null) return existing;
    final c = Cell();
    if (create) rowMap[col] = c;
    return c;
  }

  void putCell(int col, int row, Cell cell) {
    cells.putIfAbsent(row, () => <int, Cell>{})[col] = cell;
    if (row >= rowCount) rowCount = row + 1;
    if (col >= colCount) colCount = col + 1;
  }

  bool removeCell(int col, int row) {
    final rowMap = cells[row];
    if (rowMap == null) return false;
    final removed = rowMap.remove(col) != null;
    if (rowMap.isEmpty) cells.remove(row);
    return removed;
  }

  double colWidth(int col) => colWidths[col] ?? defaultColWidth;

  double rowHeight(int row) => rowHeights[row] ?? defaultRowHeight;

  double get totalWidth {
    var sum = 0.0;
    for (var c = 0; c < colCount; c++) {
      sum += colWidth(c);
    }
    return sum;
  }

  MergeRange? mergeAt(int col, int row) {
    for (final m in merges) {
      if (m.contains(col, row)) return m;
    }
    return null;
  }

  bool isMergeAnchor(int col, int row) {
    final m = mergeAt(col, row);
    return m != null && m.col1 == col && m.row1 == row;
  }

  void addMerge(MergeRange range) {
    merges.removeWhere((m) => m.intersects(range));
    merges.add(range);
  }

  /// Returns the number of non-empty cells, used by the status bar.
  int get filledCellCount {
    var count = 0;
    for (final row in cells.values) {
      for (final c in row.values) {
        if (c.text.isNotEmpty) count++;
      }
    }
    return count;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'rows': rowCount,
        'cols': colCount,
        'cells': cells.map((r, cols) => MapEntry(r.toString(), cols.map((c, cell) => MapEntry(c.toString(), cell.toJson())))),
        'cw': colWidths.map((k, v) => MapEntry(k.toString(), v)),
        'rh': rowHeights.map((k, v) => MapEntry(k.toString(), v)),
        'merges': merges.map((m) => m.toJson()).toList(),
        'fr': frozenRows,
        'fc': frozenCols,
        'tab': tabColor,
      };

  static Sheet fromJson(Map<String, dynamic> json) {
    final sheet = Sheet(
      id: json['id'] as String,
      name: json['name'] as String,
      rowCount: (json['rows'] as num?)?.toInt() ?? 200,
      colCount: (json['cols'] as num?)?.toInt() ?? 26,
    );
    final rawCells = json['cells'] as Map<String, dynamic>? ?? {};
    rawCells.forEach((rowKey, cols) {
      final row = int.parse(rowKey);
      (cols as Map<String, dynamic>).forEach((colKey, cellJson) {
        sheet.putCell(int.parse(colKey), row, Cell.fromJson(cellJson as Map<String, dynamic>));
      });
    });
    (json['cw'] as Map<String, dynamic>? ?? {}).forEach((k, v) => sheet.colWidths[int.parse(k)] = (v as num).toDouble());
    (json['rh'] as Map<String, dynamic>? ?? {}).forEach((k, v) => sheet.rowHeights[int.parse(k)] = (v as num).toDouble());
    for (final m in (json['merges'] as List? ?? const [])) {
      sheet.merges.add(MergeRange.fromJson(m as Map<String, dynamic>));
    }
    sheet.frozenRows = (json['fr'] as num?)?.toInt() ?? 0;
    sheet.frozenCols = (json['fc'] as num?)?.toInt() ?? 0;
    sheet.tabColor = (json['tab'] as int?) ?? 0xFF2B7FF3;
    return sheet;
  }

  Sheet clone() => Sheet.fromJson(toJson())..name = name;

  /// Insert [count] rows before [at].
  void insertRows(int at, int count) {
    final moved = <int, Map<int, Cell>>{};
    final rows = cells.keys.toList()..sort((a, b) => b.compareTo(a));
    for (final row in rows) {
      final target = row >= at ? row + count : row;
      moved[target] = cells[row]!;
    }
    cells
      ..clear()
      ..addAll(moved);
    for (final m in merges) {
      if (m.row1 >= at) m.row1 += count;
      if (m.row2 >= at) m.row2 += count;
    }
    rowCount += count;
  }

  void insertColumns(int at, int count) {
    final newCells = <int, Map<int, Cell>>{};
    cells.forEach((row, cols) {
      final updated = <int, Cell>{};
      cols.forEach((col, cell) {
        updated[col >= at ? col + count : col] = cell;
      });
      newCells[row] = updated;
    });
    cells
      ..clear()
      ..addAll(newCells);
    for (final m in merges) {
      if (m.col1 >= at) m.col1 += count;
      if (m.col2 >= at) m.col2 += count;
    }
    colCount += count;
  }

  void deleteRows(int at, int count) {
    final newCells = <int, Map<int, Cell>>{};
    cells.forEach((row, cols) {
      if (row >= at && row < at + count) return;
      newCells[row > at ? row - count : row] = cols;
    });
    cells
      ..clear()
      ..addAll(newCells);
    merges.removeWhere((m) => m.row1 >= at && m.row2 < at + count);
    for (final m in merges) {
      if (m.row1 >= at + count) m.row1 -= count;
      if (m.row2 >= at + count) m.row2 -= count;
    }
    rowCount = math.max(1, rowCount - count);
  }

  void deleteColumns(int at, int count) {
    final newCells = <int, Map<int, Cell>>{};
    cells.forEach((row, cols) {
      final updated = <int, Cell>{};
      cols.forEach((col, cell) {
        if (col >= at && col < at + count) return;
        updated[col > at ? col - count : col] = cell;
      });
      if (updated.isNotEmpty) newCells[row] = updated;
    });
    cells
      ..clear()
      ..addAll(newCells);
    merges.removeWhere((m) => m.col1 >= at && m.col2 < at + count);
    for (final m in merges) {
      if (m.col1 >= at + count) m.col1 -= count;
      if (m.col2 >= at + count) m.col2 -= count;
    }
    colCount = math.max(1, colCount - count);
  }
}

class Workbook extends OfficeDocument {
  Workbook({
    String? id,
    String title = '无标题表格',
    List<Sheet>? sheets,
    int activeSheet = 0,
  })  : sheets = sheets ?? [Sheet(id: 's1', name: 'Sheet1')],
        _activeIndex = activeSheet,
        super(kind: DocKind.sheet, id: id ?? nextDocumentId(), title: title);

  final List<Sheet> sheets;
  int _activeIndex;

  /// Incremented on every recalculation so views can invalidate caches.
  int recalcStamp = 0;

  int get activeIndex => _activeIndex.clamp(0, sheets.length - 1) as int;

  set activeIndex(int value) {
    _activeIndex = value.clamp(0, sheets.length - 1) as int;
    notifyListeners();
  }

  Sheet get activeSheet => sheets[activeIndex];

  Sheet? sheetByName(String name) {
    for (final s in sheets) {
      if (s.name.toLowerCase() == name.toLowerCase()) return s;
    }
    return null;
  }

  Sheet addSheet({String? name}) {
    var index = sheets.length + 1;
    String candidate = name ?? 'Sheet$index';
    while (sheetByName(candidate) != null) {
      index++;
      candidate = name ?? 'Sheet$index';
    }
    final sheet = Sheet(id: 's${DateTime.now().microsecondsSinceEpoch}', name: candidate);
    sheets.add(sheet);
    _activeIndex = sheets.length - 1;
    touch();
    return sheet;
  }

  bool removeSheet(int index) {
    if (sheets.length <= 1) return false;
    sheets.removeAt(index);
    if (_activeIndex >= sheets.length) _activeIndex = sheets.length - 1;
    touch();
    return true;
  }

  static Workbook sample({String title = '季度经营分析'}) {
    final wb = Workbook(title: title);
    final sheet = wb.sheets.first;
    sheet.name = '销售明细';

    final header = CellStyle(bold: true, fill: 0xFF1B6FF3, color: 0xFFFFFFFF, align: 1);
    const headers = ['区域', '一季度', '二季度', '三季度', '四季度', '合计', '占比'];
    for (var c = 0; c < headers.length; c++) {
      final cell = sheet.cell(c, 0)..text = headers[c];
      cell.style = header;
    }

    final data = <List<Object>>[
      ['华东', 128600, 142300, 151800, 168400],
      ['华北', 96400, 102800, 118600, 124900],
      ['华南', 112800, 121500, 133200, 141600],
      ['西南', 62800, 71400, 78600, 84200],
      ['东北', 48700, 52300, 56100, 61800],
    ];

    for (var r = 0; r < data.length; r++) {
      final row = data[r];
      final c0 = sheet.cell(0, r + 1)..text = row[0] as String;
      c0.style = const CellStyle(align: 1);
      for (var i = 1; i <= 4; i++) {
        final cell = sheet.cell(i, r + 1)..text = (row[i] as int).toString();
        cell.style = const CellStyle(numFmt: NumFmt.integer, align: 2);
      }
      final total = sheet.cell(5, r + 1)..text = '=SUM(B${r + 2}:E${r + 2})';
      total.style = const CellStyle(numFmt: NumFmt.integer, align: 2, bold: true, fill: 0xFFF2F6FE);
      sheet.cell(6, r + 1).text = '=F${r + 2}/SUM(\$F\$2:\$F\$6)';
      sheet.cell(6, r + 1).style = const CellStyle(numFmt: NumFmt.percent, align: 2);
    }

    final totalRow = data.length + 1;
    final label = sheet.cell(0, totalRow)..text = '总计';
    label.style = const CellStyle(bold: true, align: 1, fill: 0xFFEDF2FB);
    for (var c = 1; c <= 5; c++) {
      final cell = sheet.cell(c, totalRow)..text = '=SUM(${CellRef.columnName(c)}2:${CellRef.columnName(c)}${totalRow})';
      cell.style = const CellStyle(bold: true, numFmt: NumFmt.integer, align: 2, fill: 0xFFEDF2FB);
    }
    sheet.cell(6, totalRow)
      ..text = '=SUM(G2:G6)'
      ..style = const CellStyle(bold: true, numFmt: NumFmt.percent, align: 2, fill: 0xFFEDF2FB);

    final noteRow = totalRow + 2;
    sheet.cell(0, noteRow)
      ..text = '说明：合计列与占比列均为公式，可在编辑栏中查看与修改。'
      ..style = const CellStyle(italic: true, color: 0xFF6B7280);
    sheet.addMerge(MergeRange(0, noteRow, 6, noteRow));
    sheet.colWidths[0] = 96;
    sheet.colWidths[5] = 110;
    sheet.colWidths[6] = 90;
    sheet.frozenRows = 1;

    final chartSheet = Sheet(id: 's2', name: '区域汇总');
    chartSheet.cell(0, 0)
      ..text = '区域'
      ..style = const CellStyle(bold: true, fill: 0xFFF2F6FE);
    chartSheet.cell(1, 0)
      ..text = '全年合计'
      ..style = const CellStyle(bold: true, fill: 0xFFF2F6FE);
    chartSheet.cell(0, 1)
      ..text = '目标完成率'
      ..style = const CellStyle(bold: true, fill: 0xFFF2F6FE);
    for (var r = 0; r < data.length; r++) {
      chartSheet.cell(0, r + 1).text = data[r][0] as String;
      chartSheet.cell(1, r + 1)
        ..text = "='销售明细'!F${r + 2}"
        ..style = const CellStyle(numFmt: NumFmt.integer);
      chartSheet.cell(2, r + 1)
        ..text = '=B${r + 2}/600000'
        ..style = const CellStyle(numFmt: NumFmt.percent, align: 2);
    }
    chartSheet.colWidths[0] = 96;
    chartSheet.colWidths[1] = 110;
    chartSheet.colWidths[2] = 110;
    wb.sheets.add(chartSheet);
    wb.recalculate();
    return wb;
  }

  void recalculate() {
    for (final sheet in sheets) {
      for (final row in sheet.cells.values) {
        for (final cell in row.values) {
          cell.value = null;
        }
      }
    }
    recalcStamp++;
    final evaluator = FormulaEvaluator(this);
    for (final sheet in sheets) {
      for (final row in sheet.cells.values) {
        for (final cell in row.values) {
          if (cell.isFormula) {
            evaluator.evaluateCell(sheet, cell);
          } else if (cell.text.isNotEmpty) {
            cell.value = FormulaEvaluator.parseLiteral(cell.text);
          }
        }
      }
    }
  }

  /// Recalculates a single cell (used while typing in the formula bar).
  void recalculateCell(Sheet sheet, Cell cell) {
    if (!cell.isFormula) {
      cell.value = null;
      return;
    }
    FormulaEvaluator(this).evaluateCell(sheet, cell);
    recalcStamp++;
  }

  @override
  int get pageCount => sheets.length;

  @override
  String get statistics {
    var filled = 0;
    for (final s in sheets) {
      filled += s.filledCellCount;
    }
    return '$filled 个非空单元格';
  }

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'sheet',
        'title': title,
        'active': _activeIndex,
        'sheets': sheets.map((s) => s.toJson()).toList(),
      };

  @override
  void applyJson(Map<String, dynamic> json) {
    title = json['title'] as String? ?? title;
    sheets.clear();
    for (final s in (json['sheets'] as List? ?? const [])) {
      sheets.add(Sheet.fromJson(s as Map<String, dynamic>));
    }
    if (sheets.isEmpty) sheets.add(Sheet(id: 's1', name: 'Sheet1'));
    _activeIndex = (json['active'] as int?) ?? 0;
    recalculate();
  }
}
