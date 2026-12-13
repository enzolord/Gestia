import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

/// Ouvre la base dans le navigateur (SQLite compilé en WebAssembly, stocké
/// dans OPFS ou IndexedDB). Nécessite `web/sqlite3.wasm` et
/// `web/drift_worker.js` (voir docs/database.md).
QueryExecutor openGestiaConnection() {
  return driftDatabase(
    name: 'gestia',
    web: DriftWebOptions(
      sqlite3Wasm: Uri.parse('sqlite3.wasm'),
      driftWorker: Uri.parse('drift_worker.js'),
    ),
  );
}
