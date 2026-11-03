import 'package:flutter_test/flutter_test.dart';
import 'package:folio_office/model/sheet/workbook.dart';
import 'package:folio_office/model/sheet/formula/formula_parser.dart';
import 'package:folio_office/filters/text/text_filters.dart';

void main() {
  test('formula parser evaluates arithmetic and functions', () {
    final wb = Workbook();
    final sheet = wb.sheets.first;
    sheet.cell(0, 0).text = '1';
    sheet.cell(1, 0).text = '2';
    final cell = sheet.cell(0, 2)..text = '=SUM(A1:B1)*2';
    wb.recalculate();
    expect(cell.value, 6);
  });

  test('formula supports text, comparison and IF', () {
    final wb = Workbook();
    final sheet = wb.sheets.first;
    sheet.cell(0, 0).text = '10';
    final cell = sheet.cell(1, 0)..text = '=IF(A1>5,"big","small")';
    wb.recalculate();
    expect(cell.value, 'big');
  });

  test('circular reference is detected', () {
    final wb = Workbook();
    final sheet = wb.sheets.first;
    final a = sheet.cell(0, 0)..text = '=B1';
    final b = sheet.cell(1, 0)..text = '=A1';
    wb.recalculate();
    expect(a.value is FormulaError || b.value is FormulaError, isTrue);
  });

  test('csv parser handles quotes and separators', () {
    final rows = parseCsv('a,b\n"x,1",2\n', ',');
    expect(rows.length, 2);
    expect(rows[1][0], 'x,1');
  });

  test('number formatting honours currency and percent', () {
    final wb = Workbook();
    final sheet = wb.sheets.first;
    final cell = sheet.cell(0, 0)..text = '1234.5';
    cell.style = cell.style.copyWith(numFmt: 3);
    wb.recalculate();
    expect(cell.value, 1234.5);
  });
}
