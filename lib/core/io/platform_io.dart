/// Platform IO abstraction.
///
/// The suite targets both desktop and web. Desktop uses `dart:io` for path based
/// open/save, while the web build falls back to the browser's file input and a
/// download anchor.
export 'platform_io_web.dart' if (dart.library.io) 'platform_io_io.dart';
