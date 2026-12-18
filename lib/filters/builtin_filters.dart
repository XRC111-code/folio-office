import 'legacy/legacy_filters.dart';
import 'ooxml/docx_filter.dart';
import 'ooxml/pptx_filter.dart';
import 'ooxml/xlsx_filter.dart';
import 'text/text_filters.dart';
import '../core/filter.dart';

/// Registers every built-in filter, mirroring `SfxFilterContainer` bootstrap in
/// LibreOffice: one central place that knows about all import/export formats.
void registerBuiltinFilters() {
  FilterRegistry.instance.registerAll(<OfficeFilter>[
    DocxFilter(),
    XlsxFilter(),
    PptxFilter(),
    CsvFilter(),
    TxtFilter(),
    HtmlFilter(),
    FolioFilter(),
    ...legacyFilters(),
  ]);
}
