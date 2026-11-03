import '../../core/document.dart';
import 'formula/formula_engine.dart';
import 'formula/formula_parser.dart';
import 'workbook.dart';

/// Turns a cell's computed value into the string shown in the grid, applying
/// the cell's number format. This is the equivalent of LibreOffice's
/// `SvNumberFormatter` for the subset of formats the suite supports.
String formatCellValue(Cell cell) {
  final value = cell.value;
  final style = cell.style;

  if (cell.isFormula && value == null) return '';

  Object? v = value;
  if (v == null) {
    if (cell.text.isEmpty) return '';
    v = FormulaEvaluator.parseLiteral(cell.text);
  }

  if (v is FormulaError) return v.code;
  if (v is bool) return v ? 'TRUE' : 'FALSE';

  if (v is num) {
    return _formatNumber(v, style.numFmt);
  }

  final text = v.toString();
  if (style.numFmt == NumFmt.text) return text;
  return text;
}

String _groupInt(String digits) {
  if (digits.length <= 3) return digits;
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

String _fixed(num value, int decimals, {bool grouping = false}) {
  final negative = value < 0;
  final abs = value.abs().toDouble();
  var text = abs.toStringAsFixed(decimals);
  if (grouping) {
    final parts = text.split('.');
    parts[0] = _groupInt(parts[0]);
    text = parts.join('.');
  }
  return negative ? '-$text' : text;
}

String _formatNumber(num value, int fmt) {
  switch (fmt) {
    case NumFmt.number:
      return _fixed(value, 2, grouping: true);
    case NumFmt.integer:
      return _fixed(value, 0, grouping: true);
    case NumFmt.currency:
      return value < 0 ? '-¥${_fixed(-value, 2, grouping: true)}' : '¥${_fixed(value, 2, grouping: true)}';
    case NumFmt.accounting:
      return value < 0 ? '(￥${_fixed(-value, 2, grouping: true)})' : '￥ ${_fixed(value, 2, grouping: true)}';
    case NumFmt.percent:
      return '${_fixed(value * 100, 2)}%';
    case NumFmt.date:
      return formatSerialDate(value);
    case NumFmt.time:
      return formatSerialTime(value);
    case NumFmt.scientific:
      final exponent = value == 0 ? 0 : (value.abs().toDouble().toStringAsExponential(2).split('e')[1]);
      return '${(value == 0 ? 0.0 : value).toStringAsExponential(2)}';
    case NumFmt.text:
      return value is double && value == value.roundToDouble() ? value.round().toString() : value.toString();
    default:
      if (value is double) {
        if (value == value.roundToDouble() && value.abs() < 1e15) return value.round().toString();
        if (value.abs() > 1e11 || (value != 0 && value.abs() < 1e-9)) {
          return value.toStringAsExponential(4);
        }
        final text = value.toStringAsFixed(10);
        return text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
      }
      return value.toString();
  }
}

DateTime serialToDate(num serial) {
  final ms = ((serial - 25569) * 86400000).round();
  return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
}

String formatSerialDate(num serial) {
  final d = serialToDate(serial);
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

String formatSerialTime(num serial) {
  final fraction = serial - serial.floor();
  final totalSeconds = (fraction * 86400).round();
  final h = (totalSeconds ~/ 3600) % 24;
  final m = (totalSeconds % 3600) ~/ 60;
  final s = totalSeconds % 60;
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

/// Excel serial number for a date (used when exporting date cells).
num dateToSerial(DateTime date) =>
    date.millisecondsSinceEpoch / 86400000 + 25569;

/// Locale-ish abbreviation of a value, used in the status bar summary.
String summarizeSelection(Iterable<Object?> values) {
  final numbers = <num>[];
  var count = 0;
  for (final v in values) {
    if (v == null) continue;
    count++;
    if (v is num) numbers.add(v);
  }
  if (count == 0) return '就绪';
  if (numbers.isEmpty) return '计数: $count';
  final sum = numbers.fold<num>(0, (a, b) => a + b);
  final avg = sum / numbers.length;
  return '计数: $count  求和: ${formatNumberCompact(sum)}  平均值: ${formatNumberCompact(avg)}';
}
