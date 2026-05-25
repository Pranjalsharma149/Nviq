// lib/services/alert_history_store.dart
//
// Persistent alert storage — keeps 90 days of history in SQLite.
// Survives app restarts and device reboots. Auto-prunes on init.

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../models/alert_model.dart';

class AlertHistoryStore {
  static final AlertHistoryStore instance = AlertHistoryStore._();
  AlertHistoryStore._();

  static const int    retentionDays = 90;
  static const String _dbName       = 'nviq_alerts.db';
  static const String _table        = 'alerts';

  Database? _db;
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      final dir  = await getApplicationDocumentsDirectory();
      final path = p.join(dir.path, _dbName);
      _db = await openDatabase(
        path,
        version: 1,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE $_table (
              id              TEXT PRIMARY KEY,
              vehicle_id      TEXT NOT NULL,
              vehicle_reg     TEXT,
              vehicle_name    TEXT,
              vehicle_type    TEXT,
              title           TEXT,
              message         TEXT,
              type            TEXT,
              priority        TEXT,
              timestamp_ms    INTEGER NOT NULL,
              latitude        REAL,
              longitude       REAL,
              speed           REAL,
              address         TEXT,
              poc_name        TEXT,
              poc_contact     TEXT,
              is_read         INTEGER DEFAULT 0,
              is_acknowledged INTEGER DEFAULT 0
            )
          ''');
          await db.execute(
              'CREATE INDEX idx_ts ON $_table(timestamp_ms DESC)');
          await db.execute(
              'CREATE INDEX idx_vehicle ON $_table(vehicle_id, timestamp_ms DESC)');
        },
      );
      final removed = await prune();
      _initialized = true;
      debugPrint('✅ AlertHistoryStore initialized at $path '
          '(pruned $removed old entries, retention=${retentionDays}d)');
    } catch (e) {
      debugPrint('⚠️ AlertHistoryStore init error: $e');
    }
  }

  Future<int> prune() async {
    if (_db == null) return 0;
    final cutoff = DateTime.now()
        .subtract(const Duration(days: retentionDays))
        .millisecondsSinceEpoch;
    try {
      return await _db!.delete(_table,
          where: 'timestamp_ms < ?', whereArgs: [cutoff]);
    } catch (e) {
      debugPrint('⚠️ AlertHistoryStore prune error: $e');
      return 0;
    }
  }

  Future<void> insert(AlertModel a, {String? address}) async {
    if (_db == null) await initialize();
    if (_db == null) return;
    try {
      await _db!.insert(
        _table,
        {
          'id':              a.id,
          'vehicle_id':      a.vehicleId,
          'vehicle_reg':     a.vehicleReg,
          'vehicle_name':    a.vehicleName,
          'vehicle_type':    a.vehicleType,
          'title':           a.title,
          'message':         a.message,
          'type':            a.type.name,
          'priority':        a.priority.name,
          'timestamp_ms':    a.timestamp.millisecondsSinceEpoch,
          'latitude':        a.latitude,
          'longitude':       a.longitude,
          'speed':           a.speed,
          'address':         address,
          'poc_name':        a.pocName,
          'poc_contact':     a.pocContact,
          'is_read':         a.isRead ? 1 : 0,
          'is_acknowledged': a.isAcknowledged ? 1 : 0,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (e) {
      debugPrint('⚠️ AlertHistoryStore insert error: $e');
    }
  }

  Future<List<AlertModel>> loadRecent({int limit = 500}) async {
    if (_db == null) await initialize();
    if (_db == null) return [];
    try {
      final rows = await _db!.query(
        _table,
        orderBy: 'timestamp_ms DESC',
        limit: limit,
      );
      return rows.map(_rowToAlert).whereType<AlertModel>().toList();
    } catch (e) {
      debugPrint('⚠️ AlertHistoryStore loadRecent error: $e');
      return [];
    }
  }

  Future<List<AlertModel>> loadByDateRange({
    required DateTime from,
    required DateTime to,
    String? vehicleId,
    int limit = 5000,
  }) async {
    if (_db == null) await initialize();
    if (_db == null) return [];
    try {
      final where = StringBuffer('timestamp_ms BETWEEN ? AND ?');
      final args  = <Object>[
        from.millisecondsSinceEpoch,
        to.millisecondsSinceEpoch,
      ];
      if (vehicleId != null) {
        where.write(' AND vehicle_id = ?');
        args.add(vehicleId);
      }
      final rows = await _db!.query(
        _table,
        where: where.toString(),
        whereArgs: args,
        orderBy: 'timestamp_ms DESC',
        limit: limit,
      );
      return rows.map(_rowToAlert).whereType<AlertModel>().toList();
    } catch (e) {
      debugPrint('⚠️ AlertHistoryStore range query error: $e');
      return [];
    }
  }

  Future<void> markRead(String alertId) async =>
      _update(alertId, {'is_read': 1});
  Future<void> markAcknowledged(String alertId) async =>
      _update(alertId, {'is_acknowledged': 1, 'is_read': 1});
  Future<void> markAllRead() async {
    if (_db == null) return;
    try { await _db!.update(_table, {'is_read': 1}); } catch (_) {}
  }

  Future<void> _update(String id, Map<String, Object?> values) async {
    if (_db == null) return;
    try {
      await _db!.update(_table, values, where: 'id = ?', whereArgs: [id]);
    } catch (_) {}
  }

  Future<void> delete(String alertId) async {
    if (_db == null) return;
    try {
      await _db!.delete(_table, where: 'id = ?', whereArgs: [alertId]);
    } catch (_) {}
  }

  Future<void> deleteAll() async {
    if (_db == null) return;
    try { await _db!.delete(_table); } catch (_) {}
  }

  Future<int> count() async {
    if (_db == null) return 0;
    try {
      final r = await _db!.rawQuery('SELECT COUNT(*) AS c FROM $_table');
      return (r.first['c'] as int?) ?? 0;
    } catch (_) { return 0; }
  }

  AlertModel? _rowToAlert(Map<String, Object?> row) {
    try {
      final typeName     = row['type']     as String? ?? '';
      final priorityName = row['priority'] as String? ?? 'low';
      final type = AlertType.values.firstWhere(
          (e) => e.name == typeName,
          orElse: () => AlertType.idling);
      final priority = AlertPriority.values.firstWhere(
          (e) => e.name == priorityName,
          orElse: () => AlertPriority.low);
      return AlertModel(
        id:             row['id']           as String,
        vehicleId:      row['vehicle_id']   as String? ?? '',
        vehicleReg:     row['vehicle_reg']  as String? ?? '',
        vehicleName:    row['vehicle_name'] as String? ?? '',
        title:          row['title']        as String? ?? '',
        message:        row['message']      as String? ?? '',
        type:           type,
        priority:       priority,
        timestamp:      DateTime.fromMillisecondsSinceEpoch(
            row['timestamp_ms'] as int),
        latitude:       row['latitude']  as double?,
        longitude:      row['longitude'] as double?,
        speed:          (row['speed'] as num?)?.toDouble(),
        pocName:        row['poc_name']    as String?,
        pocContact:     row['poc_contact'] as String?,
        vehicleType:    row['vehicle_type'] as String?,
        isRead:         (row['is_read']         as int? ?? 0) == 1,
        isAcknowledged: (row['is_acknowledged'] as int? ?? 0) == 1,
      );
    } catch (e) {
      debugPrint('⚠️ rowToAlert error: $e');
      return null;
    }
  }
}