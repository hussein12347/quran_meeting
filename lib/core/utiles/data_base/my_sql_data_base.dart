import 'dart:io' show Directory, Platform;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:quran_meeting/core/utiles/const/const.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

import 'crud.dart';

/// SQLite implementation of [CRUD] that runs on Windows, Android and iOS
/// (Linux and macOS are supported as well).
///
/// * **Windows / Linux / macOS** use `sqflite_common_ffi`, which bundles a
///   native sqlite3 library through the `sqlite3` build hooks.
/// * **Android / iOS** use the native `sqflite` plugin, which relies on the
///   SQLite engine shipped with the operating system.
class MySqlDataBase extends CRUD {
  MySqlDataBase({this.databaseName = defaultDatabaseName});

  /// Default name of the database file.
  ///
  /// Kept unchanged for backward compatibility with databases created by
  /// previous versions of the app.
  static const String defaultDatabaseName = 'e_learning_app.db';

  /// Current schema version. Increment it whenever [_onCreate] changes.
  static const int schemaVersion = 4;

  /// `sqflite_common_ffi` must be initialised only once, and only on desktop.
  static bool _desktopFactoryInitialized = false;

  /// Name of the database file used by this instance.
  final String databaseName;

  Database? _db;
  Future<Database>? _opening;

  bool get _isDesktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  /// Returns the open database, opening it on first use.
  ///
  /// Concurrent calls share the same opening operation, so the database is
  /// never opened twice.
  Future<Database> getDatabase() async {
    final db = _db;
    if (db != null && db.isOpen) return db;

    return _opening ??= _openDatabase().whenComplete(() => _opening = null);
  }

  Future<Database> _openDatabase() async {
    if (_isDesktop) {
      _initDesktopFactory();
    }

    final databasePath = await _resolveDatabasePath();

    _db = await openDatabase(
      databasePath,
      version: schemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON;');
      },
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );

    return _db!;
  }

  /// Registers the FFI database factory once, on desktop platforms only.
  ///
  /// On Android / iOS the `sqflite` plugin registers its own factory at
  /// startup, so nothing has to be done there.
  void _initDesktopFactory() {
    if (_desktopFactoryInitialized) return;

    ffi.sqfliteFfiInit();
    if (databaseFactoryOrNull == null) {
      databaseFactory = ffi.databaseFactoryFfi;
    }
    _desktopFactoryInitialized = true;
  }

  Future<String> _resolveDatabasePath() async {
    final Directory directory;
    if (_isDesktop) {
      // Desktop: keep the database in the application support directory.
      directory = await getApplicationSupportDirectory();
    } else {
      // Android / iOS: use the standard databases directory of the plugin.
      directory = Directory(await getDatabasesPath());
    }

    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }

    return p.join(directory.path, databaseName);
  }

  /// Closes the database. It is reopened automatically on the next CRUD call.
  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $MeetingSchedule (
        $kMeetingIdColumn TEXT PRIMARY KEY,
        $kMeetingTitleColumn TEXT NOT NULL,
        $kMeetingTypeColumn TEXT NOT NULL,
        $kMeetingDateColumn TEXT,
        $kMeetingTimeColumn TEXT,
        $kMeetingRecurringColumn TEXT,
        $kMeetingNotificationsEnabledColumn INTEGER NOT NULL DEFAULT 1,
        $kMeetingRoomPasswordColumn TEXT NOT NULL DEFAULT '',
        $kMeetingIsHostColumn INTEGER NOT NULL DEFAULT 1,
        $kMeetingCreatedAtColumn TEXT NOT NULL
      )
    ''');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('DROP TABLE IF EXISTS $MeetingSchedule');
      await _onCreate(db, newVersion);
      return;
    }
    if (oldVersion < 3) {
      await db.execute(
        'ALTER TABLE $MeetingSchedule ADD COLUMN $kMeetingNotificationsEnabledColumn INTEGER NOT NULL DEFAULT 1',
      );
    }
    if (oldVersion < 4) {
      await db.execute(
        "ALTER TABLE $MeetingSchedule ADD COLUMN $kMeetingRoomPasswordColumn TEXT NOT NULL DEFAULT ''",
      );
      await db.execute(
        'ALTER TABLE $MeetingSchedule ADD COLUMN $kMeetingIsHostColumn INTEGER NOT NULL DEFAULT 1',
      );
    }
  }

  @override
  Future<bool> delete({
    required String tableName,
    required String id,
    required String columnIdName,
  }) async {
    final db = await getDatabase();
    final deleted = await db.delete(
      tableName,
      where: '$columnIdName = ?',
      whereArgs: [id],
    );
    return deleted > 0;
  }

  @override
  Future<bool> insert({
    required String tableName,
    required Map<String, dynamic> values,
  }) async {
    final db = await getDatabase();
    final inserted = await db.insert(tableName, values);
    return inserted > 0;
  }

  Future<int> insertReturnedId({
    required String tableName,
    required Map<String, dynamic> values,
  }) async {
    final db = await getDatabase();
    return db.insert(tableName, values);
  }

  @override
  Future<List<Map<String, Object?>>> select({
    required String tableName,
    required String? where,
  }) async {
    final db = await getDatabase();
    if (where == null) {
      return db.query(tableName);
    } else {
      return db.query(tableName, where: where);
    }
  }

  @override
  Future<bool> update({
    required String tableName,
    required String columnIdName,
    required String id,
    required Map<String, dynamic> values,
  }) async {
    final db = await getDatabase();
    final updated = await db.update(
      tableName,
      values,
      where: '$columnIdName = ?',
      whereArgs: [id],
    );
    return updated > 0;
  }

  @override
  Future<List<Map<String, Object?>>> selectUsingQuery({
    required String query,
    List<Object?>? arguments,
  }) async {
    final db = await getDatabase();
    return db.rawQuery(query, arguments);
  }
}
