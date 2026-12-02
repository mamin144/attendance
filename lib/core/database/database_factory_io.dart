/// Platform selector implementation for native targets
/// (see `database_factory.dart`).
///
/// On Android/iOS the default platform factory (native SQLite) is already
/// correct; this module exists to mirror the Web-conditional contract so
/// `initDatabaseFactory` can be called unconditionally from `main` without
/// ever loading Web-only code on native targets.
///
/// The whole offline attendance implementation (queue transactions, unique
/// partial indexes, guarded updates, schema migrations) runs unchanged.
library;

/// Native default: nothing to override.
Future<void> initDatabaseFactory() async {}
