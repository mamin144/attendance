/// Platform database factory selector.
///
/// Web: `database_factory_web.dart` (SQLite/WASM over IndexedDB).
/// Native (Android/iOS): `database_factory_io.dart` (default sqflite).
///
/// Conditional imports keep Web-only code out of native targets and
/// native-only code out of the Web bundle.
library;

import 'database_factory_io.dart'
    if (dart.library.html) 'database_factory_web.dart' as platform_impl;

/// Runs once during app startup, before the first
/// `OfflineDatabase.open()`.
Future<void> initDatabaseFactory() => platform_impl.initDatabaseFactory();
