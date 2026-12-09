export 'migration_file_sharer_stub.dart'
    if (dart.library.js_interop) 'migration_file_sharer_web.dart'
    if (dart.library.io) 'migration_file_sharer_io.dart';
