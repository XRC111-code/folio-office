import 'package:flutter/material.dart';

import 'app_state.dart';
import 'theme.dart';
import '../ui/shell/office_shell.dart';

class FolioApp extends StatefulWidget {
  const FolioApp({Key? key}) : super(key: key);

  @override
  State<FolioApp> createState() => _FolioAppState();
}

class _FolioAppState extends State<FolioApp> {
  final AppState _state = AppState();

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return OfficeScope(
      state: _state,
      child: MaterialApp(
        title: 'Folio Office',
        debugShowCheckedModeBanner: false,
        theme: Wps.theme(),
        home: OfficeShell(state: _state),
        scrollBehavior: const MaterialScrollBehavior().copyWith(
          scrollbars: false,
        ),
      ),
    );
  }
}
