import 'dart:io' show Directory, Platform;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:quran_meeting/core/storage/database_schema.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

/// SQLite storage for the application.
///
/// Runs on Windows, Linux and macOS through `sqflite_common_ffi`, and on
/// Android / iOS through the native `sqflite` plugin. The database file name
/// and schema version are intentionally unchanged so existing installs keep
/// their data.
class AppDatabase {
  AppDatabase({this.databaseName = defaultDatabaseName});

  /// Kept unchanged for backward compatibility with existing databases.
  static const String defaultDatabaseName = 'e_learning_app.db';

  /// Increment whenever [_onCreate] changes.
  static const int schemaVersion = 4;

  static bool _desktopFactoryInitialized = false;

  final String databaseName;

  Database? _db;
  Future<Database>? _opening;

  bool get _isDesktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  /// Returns the open database, opening it on first use. Concurrent callers
  /// share the same opening operation.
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
      directory = await getApplicationSupportDirectory();
    } else {
      directory = Directory(await getDatabasesPath());
    }

    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }

    return p.join(directory.path, databaseName);
  }

  /// Closes the database. It reopens automatically on the next call.
  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $meetingScheduleTable (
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
      await db.execute('DROP TABLE IF EXISTS $meetingScheduleTable');
      await _onCreate(db, newVersion);
      return;
    }
    if (oldVersion < 3) {
      await db.execute(
        'ALTER TABLE $meetingScheduleTable ADD COLUMN $kMeetingNotificationsEnabledColumn INTEGER NOT NULL DEFAULT 1',
      );
    }
    if (oldVersion < 4) {
      await db.execute(
        "ALTER TABLE $meetingScheduleTable ADD COLUMN $kMeetingRoomPasswordColumn TEXT NOT NULL DEFAULT ''",
      );
      await db.execute(
        'ALTER TABLE $meetingScheduleTable ADD COLUMN $kMeetingIsHostColumn INTEGER NOT NULL DEFAULT 1',
      );
    }
  }

  Future<bool> insert({
    required String tableName,
    required Map<String, dynamic> values,
  }) async {
    final db = await getDatabase();
    final inserted = await db.insert(tableName, values);
    return inserted > 0;
  }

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

  Future<List<Map<String, Object?>>> selectUsingQuery({
    required String query,
    List<Object?>? arguments,
  }) async {
    final db = await getDatabase();
    return db.rawQuery(query, arguments);
  }
}
