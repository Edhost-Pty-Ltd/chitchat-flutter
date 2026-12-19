import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'local_db_io.dart' if (dart.library.js_interop) 'local_db_web.dart';

export 'local_db_common.dart';
// SQLite needs dart:ffi, which browsers do not have; the web build gets a
// LocalDb that stores nothing (Firestore keeps its own cache there).
export 'local_db_io.dart' if (dart.library.js_interop) 'local_db_web.dart';

/// Opened in bootstrap() and overridden there.
final localDbProvider = Provider<LocalDb>((ref) => LocalDb.disabled());

