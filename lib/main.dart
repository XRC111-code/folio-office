import 'package:flutter/material.dart';

import 'app/folio_app.dart';
import 'filters/builtin_filters.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  registerBuiltinFilters();
  runApp(const FolioApp());
}
