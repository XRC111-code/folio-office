import 'dart:math' as math;

import '../workbook.dart';
import 'formula_parser.dart';

/// A rectangular block of evaluated cell values.
class FormulaRange {
  FormulaRange(this.rows);

  final List<List<Object?>> rows;

  int get rowCount => rows.length;
  int get colCount => rows.isEmpty ? 0 : rows.first.length;

  Iterable<Object?> get flat sync* {
    for (final row in rows) {
      for (final v in row) {
        yield v;
      }
    }
  }

  Object? at(int r, int c) {
    if (r < 0 || r >= rows.length) return null;
    final row = rows[r];
    if (c < 0 || c >= row.length) return null;
    return row[c];
  }
}

/// Evaluates formulas against a [Workbook].
///
/// Values are recomputed lazily with a per-run memo cache and a "visiting" set
/// for circular reference detection, which is also how Calc and Univer avoid
/// infinite recursion on `A1 = B1`, `B1 = A1`.
class FormulaEvaluator {
  FormulaEvaluator(this.workbook) {
    ensureFormulaFunctions();
  }

  final Workbook workbook;
  final Map<String, Object?> _cache = {};
  final Set<String> _visiting = {};

  Object? evaluateCell(Sheet sheet, Cell cell) {
    if (!cell.isFormula) {
      cell.value = parseLiteral(cell.text);
      return cell.value;
    }
    final value = _evaluateFormula(cell.formula, sheet);
    cell.value = value;
    return value;
  }

  /// Evaluates a formula string in the context of [sheet].
  Object? evaluate(String formula, Sheet sheet) => _evaluateFormula(formula, sheet);

  Object? _evaluateFormula(String formula, Sheet sheet) {
    try {
      final node = FormulaParser(formula).parse();
      return _eval(node, sheet);
    } catch (_) {
      return FormulaError.value;
    }
  }

  // ---------------------------------------------------------------------------
  // Literal parsing
  // ---------------------------------------------------------------------------

  static Object? parseLiteral(String text) {
    if (text.isEmpty) return null;
    final trimmed = text.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('=')) return null;
    final lower = trimmed.toLowerCase();
    if (lower == 'true') return true;
    if (lower == 'false') return false;
    if (trimmed.endsWith('%')) {
      final parsed = double.tryParse(trimmed.substring(0, trimmed.length - 1).replaceAll(',', ''));
      if (parsed != null) return parsed / 100;
    }
    final cleaned = trimmed.replaceAll(',', '');
    final number = num.tryParse(cleaned);
    if (number != null) return number;
    // 1,234.5 or currency prefixed values still read as numbers in the grid.
    final currency = RegExp(r'^[¥￥$€£]\s*-?[\d,]+(\.\d+)?$');
    if (currency.hasMatch(trimmed)) {
      final n = num.tryParse(trimmed.replaceAll(RegExp(r'[¥￥$€£,\s]'), ''));
      if (n != null) return n;
    }
    return text;
  }

  // ---------------------------------------------------------------------------
  // Evaluation
  // ---------------------------------------------------------------------------

  Object? _eval(FNode node, Sheet sheet) {
    if (node is FNumber) return node.value;
    if (node is FString) return node.value;
    if (node is FBool) return node.value;
    if (node is FErrorLit) return node.error;

    if (node is FRef) {
      final target = _resolveSheet(node.sheet, sheet);
      if (target == null) return FormulaError.ref;
      return _cellValue(target, node.col, node.row);
    }

    if (node is FRange) {
      final target = _resolveSheet(node.sheet, sheet);
      if (target == null) return FormulaError.ref;
      final rows = <List<Object?>>[];
      for (var r = node.row1; r <= node.row2; r++) {
        final row = <Object?>[];
        for (var c = node.col1; c <= node.col2; c++) {
          row.add(_cellValue(target, c, r));
        }
        rows.add(row);
      }
      return FormulaRange(rows);
    }

    if (node is FUnary) {
      final value = _eval(node.operand, sheet);
      if (value is FormulaError) return value;
      if (value is FormulaRange) return FormulaError.value;
      final number = _number(value);
      if (number == null) return FormulaError.value;
      return node.op == '-' ? -number : number;
    }

    if (node is FPercent) {
      final value = _eval(node.operand, sheet);
      if (value is FormulaError) return value;
      final number = _number(value);
      if (number == null) return FormulaError.value;
      return number / 100;
    }

    if (node is FBinary) {
      return _evalBinary(node, sheet);
    }

    if (node is FFunc) {
      return _evalFunction(node, sheet);
    }

    return FormulaError.parse;
  }

  Sheet? _resolveSheet(String? name, Sheet current) {
    if (name == null) return current;
    return workbook.sheetByName(name);
  }

  Object? _cellValue(Sheet sheet, int col, int row) {
    final cell = sheet.cellOrNull(col, row);
    if (cell == null || cell.text.isEmpty) return null;
    final key = '${sheet.name}:$col,$row';
    if (_cache.containsKey(key)) return _cache[key];
    if (_visiting.contains(key)) return FormulaError.circular;
    _visiting.add(key);
    Object? value;
    try {
      if (cell.isFormula) {
        value = _evaluateFormula(cell.formula, sheet);
      } else {
        value = parseLiteral(cell.text);
      }
    } finally {
      _visiting.remove(key);
    }
    _cache[key] = value;
    return value;
  }

  Object? _evalBinary(FBinary node, Sheet sheet) {
    final left = _eval(node.left, sheet);
    if (left is FormulaError) return left;
    final right = _eval(node.right, sheet);
    if (right is FormulaError) return right;

    final op = node.op;
    if (op == '&') {
      if (left is FormulaRange || right is FormulaRange) return FormulaError.value;
      return '${_text(left)}${_text(right)}';
    }

    if (['=', '<>', '<', '>', '<=', '>='].contains(op)) {
      final comparison = _compare(left, right);
      switch (op) {
        case '=':
          return comparison == 0;
        case '<>':
          return comparison != 0;
        case '<':
          return comparison < 0;
        case '>':
          return comparison > 0;
        case '<=':
          return comparison <= 0;
        case '>=':
          return comparison >= 0;
      }
    }

    final a = _number(left);
    final b = _number(right);
    if (a == null || b == null) return FormulaError.value;
    switch (op) {
      case '+':
        return a + b;
      case '-':
        return a - b;
      case '*':
        return a * b;
      case '/':
        if (b == 0) return FormulaError.div0;
        return a / b;
      case '^':
        final result = math.pow(a, b);
        if (result is double && (result.isNaN || result.isInfinite)) return FormulaError.num;
        return result;
    }
    return FormulaError.parse;
  }

  int _compare(Object? left, Object? right) {
    final ln = _number(left);
    final rn = _number(right);
    if (ln != null && rn != null) return ln.compareTo(rn);
    final lb = left is bool ? (left ? 1 : 0) : null;
    final rb = right is bool ? (right ? 1 : 0) : null;
    if (lb != null && rb != null) return lb.compareTo(rb);
    if (left == null && right == null) return 0;
    if (left == null) return _text(right).isEmpty ? 0 : -1;
    if (right == null) return _text(left).isEmpty ? 0 : 1;
    return _text(left).toLowerCase().compareTo(_text(right).toLowerCase());
  }

  num? _number(Object? value) {
    if (value == null) return 0;
    if (value is num) return value;
    if (value is bool) return value ? 1 : 0;
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return 0;
      return num.tryParse(trimmed.replaceAll(',', ''));
    }
    return null;
  }

  String _text(Object? value) {
    if (value == null) return '';
    if (value is double) {
      if (value == value.roundToDouble() && value.abs() < 1e15) return value.round().toString();
      return value.toString();
    }
    if (value is bool) return value ? 'TRUE' : 'FALSE';
    return value.toString();
  }

  bool _truthy(Object? value) {
    if (value is bool) return value;
    final n = _number(value);
    return n != null && n != 0;
  }

  Object? _scalar(FNode node, Sheet sheet) {
    final value = _eval(node, sheet);
    if (value is FormulaRange) {
      return value.rowCount > 0 && value.colCount > 0 ? value.at(0, 0) : null;
    }
    return value;
  }

  Object? _evalFunction(FFunc node, Sheet sheet) {
    final name = node.name;

    // Lazy / control-flow functions.
    switch (name) {
      case 'IF':
        if (node.args.isEmpty) return FormulaError.value;
        final condition = _scalar(node.args[0], sheet);
        if (condition is FormulaError) return condition;
        if (_truthy(condition)) {
          return node.args.length > 1 ? _scalar(node.args[1], sheet) : true;
        }
        return node.args.length > 2 ? _scalar(node.args[2], sheet) : false;
      case 'IFERROR':
        if (node.args.isEmpty) return FormulaError.value;
        final value = _scalar(node.args[0], sheet);
        if (value is FormulaError) {
          return node.args.length > 1 ? _scalar(node.args[1], sheet) : '';
        }
        return value;
      case 'IFNA':
        if (node.args.isEmpty) return FormulaError.value;
        final value = _scalar(node.args[0], sheet);
        if (value == FormulaError.na) {
          return node.args.length > 1 ? _scalar(node.args[1], sheet) : '';
        }
        return value;
      case 'AND':
      case 'OR': {
        var result = name == 'AND';
        for (final arg in node.args) {
          final value = _eval(arg, sheet);
          if (value is FormulaError) return value;
          for (final item in _flatten([value])) {
            if (item is FormulaError) return item;
            if (item == null) continue;
            final truthy = _truthy(item);
            result = name == 'AND' ? (result && truthy) : (result || truthy);
            if (name == 'AND' && !result) return false;
            if (name == 'OR' && result) return true;
          }
        }
        return result;
      }
      case 'CHOOSE': {
        if (node.args.isEmpty) return FormulaError.value;
        final index = _number(_scalar(node.args[0], sheet));
        if (index == null) return FormulaError.value;
        final i = index.toInt();
        if (i < 1 || i >= node.args.length) return FormulaError.value;
        return _scalar(node.args[i], sheet);
      }
      default:
        break;
    }

    final evaluated = <Object?>[];
    for (final arg in node.args) {
      final value = _eval(arg, sheet);
      evaluated.add(value);
    }
    for (final value in evaluated) {
      if (value is FormulaError) return value;
    }
    final handler = _functions[name];
    if (handler == null) return FormulaError.name;
    try {
      return handler(evaluated);
    } catch (_) {
      return FormulaError.value;
    }
  }

  Iterable<Object?> _flatten(List<Object?> args) sync* {
    for (final arg in args) {
      if (arg is FormulaRange) {
        yield* arg.flat;
      } else {
        yield arg;
      }
    }
  }

  List<num> _numbers(List<Object?> args) {
    final result = <num>[];
    for (final arg in args) {
      if (arg is FormulaRange) {
        for (final v in arg.flat) {
          if (v is num) {
            result.add(v);
          } else if (v is bool) {
            result.add(v ? 1 : 0);
          }
        }
      } else if (arg is num) {
        result.add(arg);
      } else if (arg is bool) {
        result.add(arg ? 1 : 0);
      } else if (arg is String) {
        final n = num.tryParse(arg.trim());
        if (n != null) result.add(n);
      }
    }
    return result;
  }

  static final Map<String, Object? Function(List<Object?>)> _functions = <String, Object? Function(List<Object?>)>{};

  static void register(String name, Object? Function(List<Object?>) fn) {
    _functions[name] = fn;
  }

  // Public helpers used by function implementations.
  static num? numberOf(Object? value) {
    if (value is num) return value;
    if (value is bool) return value ? 1 : 0;
    if (value is String) return num.tryParse(value.trim());
    if (value == null) return 0;
    return null;
  }

  static String textOf(Object? value) {
    if (value == null) return '';
    if (value is double) {
      if (value == value.roundToDouble() && value.abs() < 1e15) return value.round().toString();
      return value.toString();
    }
    if (value is bool) return value ? 'TRUE' : 'FALSE';
    return value.toString();
  }
}

// -----------------------------------------------------------------------------
// Built-in function library
// -----------------------------------------------------------------------------

typedef _Fn = Object? Function(List<Object?> args);

class _FnLib {
  static num? _num(Object? v) => FormulaEvaluator.numberOf(v);
}

void _installFunctions() {
  final fns = <String, _Fn>{};

  List<num> nums(List<Object?> args) {
    final result = <num>[];
    for (final arg in args) {
      if (arg is FormulaRange) {
        for (final v in arg.flat) {
          if (v is num) {
            result.add(v);
          } else if (v is bool) {
            result.add(v ? 1 : 0);
          }
        }
      } else if (arg is num) {
        result.add(arg);
      } else if (arg is bool) {
        result.add(arg ? 1 : 0);
      } else if (arg is String) {
        final n = num.tryParse(arg.trim());
        if (n != null) result.add(n);
      }
    }
    return result;
  }

  List<Object?> flat(List<Object?> args) {
    final result = <Object?>[];
    for (final arg in args) {
      if (arg is FormulaRange) {
        result.addAll(arg.flat);
      } else {
        result.add(arg);
      }
    }
    return result;
  }

  fns['SUM'] = (args) {
    var sum = 0.0;
    for (final n in nums(args)) {
      sum += n;
    }
    return sum;
  };
  fns['PRODUCT'] = (args) {
    final values = nums(args);
    if (values.isEmpty) return 0;
    var product = 1.0;
    for (final n in values) {
      product *= n;
    }
    return product;
  };
  fns['AVERAGE'] = (args) {
    final values = nums(args);
    if (values.isEmpty) return FormulaError.div0;
    return values.reduce((a, b) => a + b) / values.length;
  };
  fns['MEDIAN'] = (args) {
    final values = nums(args)..sort();
    if (values.isEmpty) return FormulaError.num;
    final mid = values.length ~/ 2;
    if (values.length.isOdd) return values[mid];
    return (values[mid - 1] + values[mid]) / 2;
  };
  fns['COUNT'] = (args) => nums(args).length;
  fns['COUNTA'] = (args) {
    var count = 0;
    for (final v in flat(args)) {
      if (v != null && v != '') count++;
    }
    return count;
  };
  fns['COUNTBLANK'] = (args) {
    var count = 0;
    for (final v in flat(args)) {
      if (v == null || v == '') count++;
    }
    return count;
  };
  fns['MAX'] = (args) {
    final values = nums(args);
    if (values.isEmpty) return 0;
    return values.reduce(math.max);
  };
  fns['MIN'] = (args) {
    final values = nums(args);
    if (values.isEmpty) return 0;
    return values.reduce(math.min);
  };
  fns['ABS'] = (args) {
    final v = _FnLib._num(args.isEmpty ? null : args.first);
    return v == null ? FormulaError.value : v.abs();
  };
  fns['INT'] = (args) {
    final v = _FnLib._num(args.isEmpty ? null : args.first);
    return v == null ? FormulaError.value : v.floor();
  };
  fns['ROUND'] = (args) {
    final v = _FnLib._num(args.isEmpty ? null : args.first);
    if (v == null) return FormulaError.value;
    final digits = args.length > 1 ? (_FnLib._num(args[1])?.toInt() ?? 0) : 0;
    final factor = math.pow(10, digits);
    return (v * factor).round() / factor;
  };
  fns['ROUNDUP'] = (args) {
    final v = _FnLib._num(args.isEmpty ? null : args.first);
    if (v == null) return FormulaError.value;
    final digits = args.length > 1 ? (_FnLib._num(args[1])?.toInt() ?? 0) : 0;
    final factor = math.pow(10, digits);
    return (v * factor).ceil() / factor;
  };
  fns['ROUNDDOWN'] = (args) {
    final v = _FnLib._num(args.isEmpty ? null : args.first);
    if (v == null) return FormulaError.value;
    final digits = args.length > 1 ? (_FnLib._num(args[1])?.toInt() ?? 0) : 0;
    final factor = math.pow(10, digits);
    return (v * factor).floor() / factor;
  };
  fns['MOD'] = (args) {
    final a = _FnLib._num(args.isEmpty ? null : args[0]);
    final b = args.length > 1 ? _FnLib._num(args[1]) : null;
    if (a == null || b == null) return FormulaError.value;
    if (b == 0) return FormulaError.div0;
    return a % b;
  };
  fns['POWER'] = (args) {
    final a = _FnLib._num(args.isEmpty ? null : args[0]);
    final b = args.length > 1 ? _FnLib._num(args[1]) : null;
    if (a == null || b == null) return FormulaError.value;
    return math.pow(a, b);
  };
  fns['SQRT'] = (args) {
    final v = _FnLib._num(args.isEmpty ? null : args.first);
    if (v == null || v < 0) return FormulaError.num;
    return math.sqrt(v);
  };
  fns['EXP'] = (args) {
    final v = _FnLib._num(args.isEmpty ? null : args.first);
    return v == null ? FormulaError.value : math.exp(v);
  };
  fns['LN'] = (args) {
    final v = _FnLib._num(args.isEmpty ? null : args.first);
    if (v == null || v <= 0) return FormulaError.num;
    return math.log(v);
  };
  fns['LOG10'] = (args) {
    final v = _FnLib._num(args.isEmpty ? null : args.first);
    if (v == null || v <= 0) return FormulaError.num;
    return math.log(v) / math.ln10;
  };
  fns['PI'] = (args) => math.pi;
  fns['RAND'] = (args) => math.Random().nextDouble();

  fns['NOT'] = (args) {
    final v = args.isEmpty ? null : args.first;
    if (v is bool) return !v;
    final n = _FnLib._num(v);
    return n == null ? FormulaError.value : n == 0;
  };

  fns['CONCATENATE'] = (args) => flat(args).map(FormulaEvaluator.textOf).join();
  fns['CONCAT'] = (args) => flat(args).map(FormulaEvaluator.textOf).join();
  fns['TEXTJOIN'] = (args) {
    if (args.length < 2) return FormulaError.value;
    final delimiter = FormulaEvaluator.textOf(args[0]);
    final ignoreEmpty = args[1] is bool ? args[1] as bool : true;
    final rest = args.sublist(2);
    final parts = flat(rest).map(FormulaEvaluator.textOf).where((e) => !ignoreEmpty || e.isNotEmpty).toList();
    return parts.join(delimiter);
  };
  fns['LEN'] = (args) => FormulaEvaluator.textOf(args.isEmpty ? null : args.first).length;
  fns['LEFT'] = (args) {
    final text = FormulaEvaluator.textOf(args.isEmpty ? null : args.first);
    final n = args.length > 1 ? (_FnLib._num(args[1])?.toInt() ?? 1) : 1;
    if (n < 0) return FormulaError.value;
    return text.substring(0, n.clamp(0, text.length) as int);
  };
  fns['RIGHT'] = (args) {
    final text = FormulaEvaluator.textOf(args.isEmpty ? null : args.first);
    final n = args.length > 1 ? (_FnLib._num(args[1])?.toInt() ?? 1) : 1;
    if (n < 0) return FormulaError.value;
    final count = n.clamp(0, text.length) as int;
    return text.substring(text.length - count);
  };
  fns['MID'] = (args) {
    final text = FormulaEvaluator.textOf(args.isEmpty ? null : args.first);
    final start = args.length > 1 ? (_FnLib._num(args[1])?.toInt() ?? 1) : 1;
    final len = args.length > 2 ? (_FnLib._num(args[2])?.toInt() ?? 0) : 0;
    if (start < 1 || len < 0) return FormulaError.value;
    final from = (start - 1).clamp(0, text.length) as int;
    final to = (from + len).clamp(0, text.length) as int;
    return text.substring(from, to);
  };
  fns['UPPER'] = (args) => FormulaEvaluator.textOf(args.isEmpty ? null : args.first).toUpperCase();
  fns['LOWER'] = (args) => FormulaEvaluator.textOf(args.isEmpty ? null : args.first).toLowerCase();
  fns['TRIM'] = (args) => FormulaEvaluator.textOf(args.isEmpty ? null : args.first).trim();
  fns['FIND'] = (args) {
    final needle = FormulaEvaluator.textOf(args.isEmpty ? null : args[0]);
    final haystack = FormulaEvaluator.textOf(args.length > 1 ? args[1] : '');
    final idx = haystack.indexOf(needle);
    return idx < 0 ? FormulaError.value : idx + 1;
  };
  fns['SUBSTITUTE'] = (args) {
    final text = FormulaEvaluator.textOf(args.isEmpty ? null : args[0]);
    final from = FormulaEvaluator.textOf(args.length > 1 ? args[1] : '');
    final to = FormulaEvaluator.textOf(args.length > 2 ? args[2] : '');
    if (from.isEmpty) return text;
    return text.replaceAll(from, to);
  };
  fns['VALUE'] = (args) {
    final v = _FnLib._num(args.isEmpty ? null : args.first);
    return v ?? FormulaError.value;
  };
  fns['TEXT'] = (args) {
    final v = _FnLib._num(args.isEmpty ? null : args.first);
    if (v == null) return FormulaError.value;
    final pattern = FormulaEvaluator.textOf(args.length > 1 ? args[1] : '0');
    if (pattern.contains('%')) return '${(v * 100).toStringAsFixed(2)}%';
    if (pattern.contains('0.00')) return v.toStringAsFixed(2);
    return v.toString();
  };

  fns['SUMIF'] = (args) {
    if (args.isEmpty) return FormulaError.value;
    final criteriaRange = args[0];
    final criteria = args.length > 1 ? args[1] : null;
    final sumRange = args.length > 2 ? args[2] : criteriaRange;
    if (criteriaRange is! FormulaRange || sumRange is! FormulaRange) return FormulaError.value;
    final predicate = _criteriaPredicate(criteria);
    var sum = 0.0;
    for (var r = 0; r < criteriaRange.rowCount; r++) {
      for (var c = 0; c < criteriaRange.colCount; c++) {
        if (predicate(criteriaRange.at(r, c))) {
          final v = sumRange.at(r, c);
          if (v is num) sum += v;
        }
      }
    }
    return sum;
  };
  fns['COUNTIF'] = (args) {
    if (args.length < 2) return FormulaError.value;
    final range = args[0];
    if (range is! FormulaRange) return FormulaError.value;
    final predicate = _criteriaPredicate(args[1]);
    var count = 0;
    for (final v in range.flat) {
      if (predicate(v)) count++;
    }
    return count;
  };
  fns['AVERAGEIF'] = (args) {
    if (args.length < 2) return FormulaError.value;
    final range = args[0];
    final avgRange = args.length > 2 ? args[2] : range;
    if (range is! FormulaRange || avgRange is! FormulaRange) return FormulaError.value;
    final predicate = _criteriaPredicate(args[1]);
    var sum = 0.0;
    var count = 0;
    for (var r = 0; r < range.rowCount; r++) {
      for (var c = 0; c < range.colCount; c++) {
        if (predicate(range.at(r, c))) {
          final v = avgRange.at(r, c);
          if (v is num) {
            sum += v;
            count++;
          }
        }
      }
    }
    if (count == 0) return FormulaError.div0;
    return sum / count;
  };
  fns['SUMPRODUCT'] = (args) {
    final ranges = args.whereType<FormulaRange>().toList();
    if (ranges.isEmpty) {
      final values = nums(args);
      return values.fold<num>(0, (a, b) => a + b);
    }
    var sum = 0.0;
    final first = ranges.first;
    for (var r = 0; r < first.rowCount; r++) {
      for (var c = 0; c < first.colCount; c++) {
        var product = 1.0;
        for (final range in ranges) {
          final v = range.at(r, c);
          product *= v is num ? v : 0;
        }
        sum += product;
      }
    }
    return sum;
  };

  fns['VLOOKUP'] = (args) {
    if (args.length < 3) return FormulaError.value;
    final needle = args[0];
    final table = args[1];
    final colIndex = _FnLib._num(args[2])?.toInt() ?? 1;
    final approximate = args.length > 3 ? args[3] == true : true;
    if (table is! FormulaRange) return FormulaError.value;
    if (colIndex < 1 || colIndex > table.colCount) return FormulaError.ref;
    Object? best;
    for (var r = 0; r < table.rowCount; r++) {
      final key = table.at(r, 0);
      if (_valuesEqual(key, needle)) return table.at(r, colIndex - 1);
      if (approximate && key is num && needle is num && key <= needle) {
        best = table.at(r, colIndex - 1);
      }
    }
    if (approximate && best != null) return best;
    return FormulaError.na;
  };
  fns['HLOOKUP'] = (args) {
    if (args.length < 3) return FormulaError.value;
    final needle = args[0];
    final table = args[1];
    final rowIndex = _FnLib._num(args[2])?.toInt() ?? 1;
    if (table is! FormulaRange) return FormulaError.value;
    if (rowIndex < 1 || rowIndex > table.rowCount) return FormulaError.ref;
    for (var c = 0; c < table.colCount; c++) {
      if (_valuesEqual(table.at(0, c), needle)) return table.at(rowIndex - 1, c);
    }
    return FormulaError.na;
  };
  fns['INDEX'] = (args) {
    if (args.length < 2) return FormulaError.value;
    final range = args[0];
    if (range is! FormulaRange) return FormulaError.value;
    final r = (_FnLib._num(args[1])?.toInt() ?? 1) - 1;
    final c = args.length > 2 ? (_FnLib._num(args[2])?.toInt() ?? 1) - 1 : 0;
    final v = range.at(r, c);
    return v ?? FormulaError.ref;
  };
  fns['MATCH'] = (args) {
    if (args.length < 2) return FormulaError.value;
    final needle = args[0];
    final range = args[1];
    if (range is! FormulaRange) return FormulaError.value;
    final values = range.rowCount >= range.colCount && range.colCount == 1
        ? List<Object?>.generate(range.rowCount, (r) => range.at(r, 0))
        : List<Object?>.generate(range.colCount, (c) => range.at(0, c));
    for (var i = 0; i < values.length; i++) {
      if (_valuesEqual(values[i], needle)) return i + 1;
    }
    return FormulaError.na;
  };

  fns['TODAY'] = (args) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day).millisecondsSinceEpoch / 86400000 + 25569;
  };
  fns['NOW'] = (args) => DateTime.now().millisecondsSinceEpoch / 86400000 + 25569;
  fns['YEAR'] = (args) {
    final serial = _FnLib._num(args.isEmpty ? null : args.first) ?? 0;
    return DateTime.fromMillisecondsSinceEpoch(((serial - 25569) * 86400000).round(), isUtc: true).year;
  };
  fns['MONTH'] = (args) {
    final serial = _FnLib._num(args.isEmpty ? null : args.first) ?? 0;
    return DateTime.fromMillisecondsSinceEpoch(((serial - 25569) * 86400000).round(), isUtc: true).month;
  };
  fns['DAY'] = (args) {
    final serial = _FnLib._num(args.isEmpty ? null : args.first) ?? 0;
    return DateTime.fromMillisecondsSinceEpoch(((serial - 25569) * 86400000).round(), isUtc: true).day;
  };

  FormulaEvaluator._functions.addAll(fns);
}

bool _valuesEqual(Object? a, Object? b) {
  if (a is num && b is num) return a == b;
  final as = FormulaEvaluator.textOf(a).toLowerCase();
  final bs = FormulaEvaluator.textOf(b).toLowerCase();
  return as == bs;
}

bool Function(Object?) _criteriaPredicate(Object? criteria) {
  if (criteria is num) {
    return (v) => v is num && v == criteria;
  }
  final text = FormulaEvaluator.textOf(criteria);
  final match = RegExp(r'^(>=|<=|<>|>|<|=)?(.*)$').firstMatch(text);
  if (match == null) return (v) => _valuesEqual(v, criteria);
  final op = match.group(1) ?? '=';
  final raw = match.group(2) ?? '';
  final targetNumber = num.tryParse(raw);
  final target = targetNumber ?? raw.toLowerCase();
  return (v) {
    final vn = v is num ? v : (v is String ? num.tryParse(v) : null);
    final numTarget = targetNumber;
    if (numTarget != null && vn != null) {
      switch (op) {
        case '>':
          return vn > numTarget;
        case '<':
          return vn < numTarget;
        case '>=':
          return vn >= numTarget;
        case '<=':
          return vn <= numTarget;
        case '<>':
          return vn != numTarget;
        default:
          return vn == numTarget;
      }
    }
    final vs = FormulaEvaluator.textOf(v).toLowerCase();
    switch (op) {
      case '>':
        return vs.compareTo(target as String) > 0;
      case '<':
        return vs.compareTo(target as String) < 0;
      case '>=':
        return vs.compareTo(target as String) >= 0;
      case '<=':
        return vs.compareTo(target as String) <= 0;
      case '<>':
        return vs != target;
      default:
        return vs == target;
    }
  };
}

bool _functionsInstalled = false;

void ensureFormulaFunctions() {
  if (_functionsInstalled) return;
  _functionsInstalled = true;
  _installFunctions();
}
