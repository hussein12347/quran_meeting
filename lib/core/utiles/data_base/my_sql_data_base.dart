import 'dart:io' show Platform;

import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:quran_meeting/core/utiles/const/const.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'crud.dart';

class MySqlDataBase extends CRUD {
  Database? _db;

  Future<Database?> getDatabase() async {
    if (_db == null || !_db!.isOpen) {
      await _initDatabase();
    }
    return _db;
  }

  Future<String> _getDatabasePath() async {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      // Desktop: store in the application support directory
      final dir = await getApplicationSupportDirectory();
      await dir.create(recursive: true);
      return join(dir.path, "e_learning_app.db");
    } else {
      // Android / iOS
      final dbPath = await getDatabasesPath();
      return join(dbPath, "e_learning_app.db");
    }
  }

  Future<void> _initDatabase() async {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    final realDatabasePath = await _getDatabasePath();

    _db = await openDatabase(
      realDatabasePath,
      version: 4,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onOpen: (db) async {
        await db.execute('PRAGMA foreign_keys = ON;');
      },
    );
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
    required String ColumnIDName,
  }) async {
    final db = await getDatabase();
    final deleted = await db!.delete(
      tableName,
      where: "$ColumnIDName = ?",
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
    final inserted = await db!.insert(tableName, values);
    return inserted > 0;
  }

  Future<int> insertReturnedId({
    required String tableName,
    required Map<String, dynamic> values,
  }) async {
    final db = await getDatabase();
    return await db!.insert(tableName, values);
  }

  @override
  Future<List<Map<String, Object?>>> select({
    required String tableName,
    required String? where,
  }) async {
    final db = await getDatabase();
    if (where == null) {
      return await db!.query(tableName);
    } else {
      return await db!.query(tableName, where: where);
    }
  }

  @override
  Future<bool> update({
    required String tableName,
    required String ColumnIDName,
    required String id,
    required Map<String, dynamic> values,
  }) async {
    final db = await getDatabase();
    final updated = await db!.update(
      tableName,
      values,
      where: "$ColumnIDName = ?",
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
    return await db!.rawQuery(query, arguments);
  }
}
