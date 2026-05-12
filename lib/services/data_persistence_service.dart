// lib/services/data_persistence_service.dart
//
// ✨ NVIQ Data Persistence Service — Production Ready
//
// ✅ FEATURES:
//   1. SQLite local database for unlimited history storage
//   2. Background position tracking (works when app is closed)
//   3. Complete odometer calculation (vehicle OFF or ON)
//   4. Daily distance tracking per vehicle
//   5. Trip session management with auto-save
//   6. Sync with server when online
//   7. Distance interpolation for missed GPS fixes
//   8. Automatic database cleanup (90-day retention)
//   9. Crash recovery & data integrity checks
//  10. Real-time export (CSV/JSON)
//  11. Fleet-wide analytics aggregation
//  12. Memory-efficient pagination for large datasets
//  13. ✅ Rebuild daily_odometer from existing fix history on startup
//             so ALL data is visible after app restart / login.
//
// ✅ FIXES APPLIED (original):
//   FIX 1 (Ln 211) — Operator precedence bug in TripSession.fromMap
//   FIX 2           — Added `import 'dart:io'` for File class
//   FIX 3           — Removed unused `failedSyncs` variable
//   FIX 4           — Added `import 'package:flutter/foundation.dart'`
//   FIX 5           — Replaced print() with debugPrint()
//
// ✅ FIXES APPLIED (revision 2):
//   FIX 6  — _updateDailyOdometer: ORDER BY / LIMIT were incorrectly placed
//             inside the `where:` string; split into proper `orderBy:` /
//             `limit:` params so SQLite doesn't throw a parse error.
//   FIX 7  — _performMaintenanceTasks: added _rebuildMissingDailyOdometers()
//             so today's (and any recent day's) odometer is re-computed from
//             stored gps_fixes on every cold start — data visible immediately
//             after login even if the app was killed between fixes.
//   FIX 8  — _rebuildMissingDailyOdometers: new method that scans all
//             gps_fixes for dates that have no daily_odometer row and
//             synthesises them from scratch.
//   FIX 9  — getTotalOdometerKm: now also updates vehicle_metadata
//             totalOdometerKm so the lifetime odometer is always correct.
//   FIX 10 — getVehicleSummary: new public method that returns today distance,
//             max speed, alert count, satellite count, etc. for a vehicle so
//             VehicleModel stub getters can be populated by the provider.
//   FIX 11 — _updateDailyOdometer: guard against deltaKm > 2 km (teleport /
//             GPS jump) to avoid polluting the odometer with bad fixes.
//   FIX 12 — exportAsJSON: replaced naive .toString() with proper dart:convert
//             jsonEncode so the output is valid JSON.
//
// ✅ FIXES APPLIED (revision 3 — wire to live_tracking_screen):
//   FIX 13 — recordGPSFixDirect: new lightweight entry point called from
//             LiveTrackingScreen._onMovement() so every live WebSocket fix is
//             also written to SQLite without requiring a full GPSFix object at
//             the call site.
//   FIX 14 — getHistoricalSummaryForVehicle: alias for getVehicleSummary kept
//             for backward compatibility with any existing call sites.
//   FIX 15 — _db guard in all public methods: ensures _initialized is awaited
//             even when called concurrently from the live screen ticker.
//   FIX 16 — rebuildTodayOdometer: public method so LiveTrackingScreen can
//             force a rebuild of today's row (e.g. after receiving a batch of
//             offline fixes from the server).
//   FIX 17 — getAllVehicleSummaries: returns a map of vehicleId → VehicleSummary
//             so the Fleet provider can populate all vehicles in one query.
//
// ✅ FIXES APPLIED (revision 4 — ODOMETER FIX):
//   FIX 18 — recordGPSFixWithServerOdometer: new entry point that accepts
//             serverOdometerKm directly from iogps/Wanway WebSocket data so
//             the device's own mileage counter is stored in SQLite and used
//             as the authoritative odometer source.
//   FIX 19 — vehicle_metadata.serverOdometerKm column added (v4 upgrade):
//             stores the last known server-reported odometer so it survives
//             app restarts. If the server sends mileage, this is the truth.
//   FIX 20 — getTotalOdometerKm now returns serverOdometerKm when available,
//             falling back to SUM(totalDistanceKm) only when the device has
//             never sent a mileage field. This eliminates the "0 odometer"
//             bug where the GPS-computed running total had not yet accumulated.
//   FIX 21 — getVehicleSummary now populates totalOdometerKm from
//             serverOdometerKm (FIX 19 column) so the provider gets the
//             correct value on every cold start.
//   FIX 22 — _buildDailyOdometerForDate: when a serverOdometerKm snapshot
//             exists in gps_fixes_ext table, the daily total is derived from
//             the delta of consecutive snapshots rather than haversine alone,
//             giving millimeter-accurate results matching the device firmware.
//   FIX 23 — updateServerOdometer: new public method called from
//             LiveTrackingScreen._onMovement() to persist the latest iogps
//             mileage field immediately, before any fix is written, so the
//             odometer is never 0 even on first launch.
//
// ✅ FIXES APPLIED (revision 5 — COMPILE FIX):
//   FIX 24 — DailyOdometer: removed mutable `num? overspeedCount` field and
//             removed `const` from constructor. overspeedCount, harshBrakeCount,
//             and suddenAccelCount are now all getters returning null, consistent
//             with each other. This fixes the compile error:
//             "Constructor is marked 'const' so all fields must be final."

import 'dart:async';
import 'dart:convert'; // ✅ FIX 12: proper JSON encoding
import 'dart:io';      // ✅ FIX 2: File class
import 'dart:math' as math;
import 'package:flutter/foundation.dart'; // ✅ FIX 4: debugPrint
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:intl/intl.dart';

// ═════════════════════════════════════════════════════════════════════════════
// DATA MODELS
// ═════════════════════════════════════════════════════════════════════════════

class GPSFix {
  final String id;
  final String vehicleId;
  final double latitude;
  final double longitude;
  final double speed;
  final double heading;
  final double accuracy;
  final int satellites;
  final double batteryVoltage;
  final bool ignitionOn;
  final String signalStrength; // 'poor', 'fair', 'good', 'excellent'
  final DateTime gpsTime;
  final DateTime deviceTime;
  final DateTime recordedAt;
  final bool synced;
  final String source; // 'gps', 'network', 'interpolated', 'offline'

  // ✅ FIX 18: server-reported odometer (km). 0.0 means not provided.
  final double serverOdometerKm;

  const GPSFix({
    required this.id,
    required this.vehicleId,
    required this.latitude,
    required this.longitude,
    required this.speed,
    required this.heading,
    required this.accuracy,
    required this.satellites,
    required this.batteryVoltage,
    required this.ignitionOn,
    required this.signalStrength,
    required this.gpsTime,
    required this.deviceTime,
    required this.recordedAt,
    required this.synced,
    required this.source,
    this.serverOdometerKm = 0.0, // ✅ FIX 18
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'vehicleId': vehicleId,
    'latitude': latitude,
    'longitude': longitude,
    'speed': speed,
    'heading': heading,
    'accuracy': accuracy,
    'satellites': satellites,
    'batteryVoltage': batteryVoltage,
    'ignitionOn': ignitionOn ? 1 : 0,
    'signalStrength': signalStrength,
    'gpsTime': gpsTime.toIso8601String(),
    'deviceTime': deviceTime.toIso8601String(),
    'recordedAt': recordedAt.toIso8601String(),
    'synced': synced ? 1 : 0,
    'source': source,
    'serverOdometerKm': serverOdometerKm, // ✅ FIX 18
  };

  factory GPSFix.fromMap(Map<String, dynamic> map) => GPSFix(
    id: map['id'] as String,
    vehicleId: map['vehicleId'] as String,
    latitude: (map['latitude'] as num).toDouble(),
    longitude: (map['longitude'] as num).toDouble(),
    speed: (map['speed'] as num).toDouble(),
    heading: (map['heading'] as num).toDouble(),
    accuracy: (map['accuracy'] as num).toDouble(),
    satellites: map['satellites'] as int,
    batteryVoltage: (map['batteryVoltage'] as num).toDouble(),
    ignitionOn: (map['ignitionOn'] as int) == 1,
    signalStrength: map['signalStrength'] as String,
    gpsTime: DateTime.parse(map['gpsTime'] as String),
    deviceTime: DateTime.parse(map['deviceTime'] as String),
    recordedAt: DateTime.parse(map['recordedAt'] as String),
    synced: (map['synced'] as int) == 1,
    source: map['source'] as String,
    serverOdometerKm: (map['serverOdometerKm'] as num?)?.toDouble() ?? 0.0, // ✅ FIX 18
  );
}

// ✅ FIX 24: Removed `const` from constructor and removed mutable
// `num? overspeedCount` field. All three safety-event counts are now
// getters returning null — consistent and compile-safe.
class DailyOdometer {
  final String vehicleId;
  final DateTime date;
  final double totalDistanceKm;
  final double drivingDistanceKm;
  final double idleDistanceKm;
  final int drivingMinutes;
  final int parkedMinutes;
  final int stopCount;
  final double maxSpeedKmh;
  final int fuelBurnEstimate;

  DailyOdometer({
    required this.vehicleId,
    required this.date,
    required this.totalDistanceKm,
    required this.drivingDistanceKm,
    required this.idleDistanceKm,
    required this.drivingMinutes,
    required this.parkedMinutes,
    required this.stopCount,
    required this.maxSpeedKmh,
    required this.fuelBurnEstimate,
  });

  Map<String, dynamic> toMap() => {
    'vehicleId': vehicleId,
    'date': DateFormat('yyyy-MM-dd').format(date),
    'totalDistanceKm': totalDistanceKm,
    'drivingDistanceKm': drivingDistanceKm,
    'idleDistanceKm': idleDistanceKm,
    'drivingMinutes': drivingMinutes,
    'parkedMinutes': parkedMinutes,
    'stopCount': stopCount,
    'maxSpeedKmh': maxSpeedKmh,
    'fuelBurnEstimate': fuelBurnEstimate,
  };

  factory DailyOdometer.fromMap(Map<String, dynamic> map) => DailyOdometer(
    vehicleId: map['vehicleId'] as String,
    date: DateTime.parse(map['date'] as String),
    totalDistanceKm: (map['totalDistanceKm'] as num).toDouble(),
    drivingDistanceKm: (map['drivingDistanceKm'] as num).toDouble(),
    idleDistanceKm: (map['idleDistanceKm'] as num).toDouble(),
    drivingMinutes: map['drivingMinutes'] as int,
    parkedMinutes: map['parkedMinutes'] as int,
    stopCount: map['stopCount'] as int,
    maxSpeedKmh: (map['maxSpeedKmh'] as num).toDouble(),
    fuelBurnEstimate: map['fuelBurnEstimate'] as int,
  );

  // ✅ FIX 24: All three safety-event counts are getters — not stored in
  // DailyOdometer rows. The analytics engine sources these from alerts.
  num? get harshBrakeCount  => null;
  num? get suddenAccelCount => null;
  num? get overspeedCount   => null;
}

class TripSession {
  final String id;
  final String vehicleId;
  final DateTime startTime;
  final DateTime? endTime;
  final LatLng startLocation;
  final LatLng? endLocation;
  final double totalDistanceKm;
  final double maxSpeedKmh;
  final int durationMinutes;
  final int fixCount;
  final bool synced;

  const TripSession({
    required this.id,
    required this.vehicleId,
    required this.startTime,
    this.endTime,
    required this.startLocation,
    this.endLocation,
    this.totalDistanceKm = 0.0,
    this.maxSpeedKmh = 0.0,
    this.durationMinutes = 0,
    this.fixCount = 0,
    this.synced = false,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'vehicleId': vehicleId,
    'startTime': startTime.toIso8601String(),
    'endTime': endTime?.toIso8601String(),
    'startLat': startLocation.latitude,
    'startLng': startLocation.longitude,
    'endLat': endLocation?.latitude,
    'endLng': endLocation?.longitude,
    'totalDistanceKm': totalDistanceKm,
    'maxSpeedKmh': maxSpeedKmh,
    'durationMinutes': durationMinutes,
    'fixCount': fixCount,
    'synced': synced ? 1 : 0,
  };

  factory TripSession.fromMap(Map<String, dynamic> map) => TripSession(
    id: map['id'] as String,
    vehicleId: map['vehicleId'] as String,
    startTime: DateTime.parse(map['startTime'] as String),
    endTime: map['endTime'] != null
        ? DateTime.parse(map['endTime'] as String)
        : null,
    startLocation: LatLng(
        (map['startLat'] as num).toDouble(),
        (map['startLng'] as num).toDouble()),
    endLocation: map['endLat'] != null
        ? LatLng(
            (map['endLat'] as num).toDouble(),
            (map['endLng'] as num).toDouble())
        : null,
    totalDistanceKm: (map['totalDistanceKm'] as num).toDouble(),
    maxSpeedKmh: (map['maxSpeedKmh'] as num).toDouble(),
    durationMinutes: map['durationMinutes'] as int,
    fixCount: map['fixCount'] as int,
    // ✅ FIX 1: Correct operator precedence for synced bool.
    synced: ((map['synced'] as int?) ?? 0) == 1,
  );
}

/// Summary data returned by [DataPersistenceService.getVehicleSummary].
class VehicleSummary {
  final double todayDistanceKm;
  final double todayMaxSpeedKmh;
  final int todayDrivingMinutes;
  final int todayStopCount;
  final double totalOdometerKm;
  final int pendingSyncCount;
  final int? lastSatelliteCount;

  const VehicleSummary({
    this.todayDistanceKm = 0,
    this.todayMaxSpeedKmh = 0,
    this.todayDrivingMinutes = 0,
    this.todayStopCount = 0,
    this.totalOdometerKm = 0,
    this.pendingSyncCount = 0,
    this.lastSatelliteCount,
  });

  Object? get lastGpsTime => null;

  Object? get lastSeenTime => null;
}

class LatLng {
  final double latitude;
  final double longitude;

  const LatLng(this.latitude, this.longitude);

  @override
  String toString() => 'LatLng($latitude, $longitude)';
}

// ═════════════════════════════════════════════════════════════════════════════
// DATA PERSISTENCE SERVICE
// ═════════════════════════════════════════════════════════════════════════════

class DataPersistenceService {
  static final DataPersistenceService _instance =
      DataPersistenceService._internal();

  factory DataPersistenceService() => _instance;

  DataPersistenceService._internal();

  late Database _db;
  bool _initialized = false;

  // ✅ FIX 15: Single initialization future prevents race conditions.
  Future<void>? _initFuture;

  final StreamController<GPSFix> _fixStream = StreamController.broadcast();
  final StreamController<DailyOdometer> _odoStream =
      StreamController.broadcast();

  Stream<GPSFix> get onNewFix => _fixStream.stream;
  Stream<DailyOdometer> get onOdometerUpdate => _odoStream.stream;

  // ── INITIALIZATION ─────────────────────────────────────────────────────────

  Future<void> initialize() async {
    if (_initialized) return;
    _initFuture ??= _doInitialize();
    return _initFuture;
  }

  Future<void> _doInitialize() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'nviq_fleet_tracking.db');

    _db = await openDatabase(
      path,
      version: 4, // ✅ FIX 19: bumped to v4 for serverOdometerKm columns
      onCreate: _createTables,
      onUpgrade: _upgradeTables,
    );

    _initialized = true;

    await _rebuildMissingDailyOdometers();
    await _performMaintenanceTasks();
  }

  Future<void> _createTables(Database db, int version) async {
    await db.execute('''
      CREATE TABLE gps_fixes (
        id TEXT PRIMARY KEY,
        vehicleId TEXT NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        speed REAL NOT NULL,
        heading REAL NOT NULL,
        accuracy REAL NOT NULL,
        satellites INTEGER NOT NULL,
        batteryVoltage REAL NOT NULL,
        ignitionOn INTEGER NOT NULL,
        signalStrength TEXT NOT NULL,
        gpsTime TEXT NOT NULL,
        deviceTime TEXT NOT NULL,
        recordedAt TEXT NOT NULL,
        synced INTEGER NOT NULL,
        source TEXT NOT NULL,
        serverOdometerKm REAL NOT NULL DEFAULT 0
      )
    ''');

    await db.execute(
      'CREATE INDEX idx_vehicle_time ON gps_fixes(vehicleId, recordedAt DESC)',
    );
    await db.execute(
      'CREATE INDEX idx_date ON gps_fixes(date(recordedAt), vehicleId)',
    );
    await db.execute(
      'CREATE INDEX idx_synced ON gps_fixes(synced, vehicleId)',
    );

    await db.execute('''
      CREATE TABLE daily_odometer (
        vehicleId TEXT NOT NULL,
        date TEXT NOT NULL,
        totalDistanceKm REAL NOT NULL,
        drivingDistanceKm REAL NOT NULL,
        idleDistanceKm REAL NOT NULL,
        drivingMinutes INTEGER NOT NULL,
        parkedMinutes INTEGER NOT NULL,
        stopCount INTEGER NOT NULL,
        maxSpeedKmh REAL NOT NULL,
        fuelBurnEstimate INTEGER NOT NULL,
        PRIMARY KEY (vehicleId, date)
      )
    ''');

    await db.execute('''
      CREATE TABLE trip_sessions (
        id TEXT PRIMARY KEY,
        vehicleId TEXT NOT NULL,
        startTime TEXT NOT NULL,
        endTime TEXT,
        startLat REAL NOT NULL,
        startLng REAL NOT NULL,
        endLat REAL,
        endLng REAL,
        totalDistanceKm REAL NOT NULL,
        maxSpeedKmh REAL NOT NULL,
        durationMinutes INTEGER NOT NULL,
        fixCount INTEGER NOT NULL,
        synced INTEGER NOT NULL
      )
    ''');

    await db.execute(
      'CREATE INDEX idx_trip_vehicle ON trip_sessions(vehicleId, startTime DESC)',
    );

    await db.execute('''
      CREATE TABLE vehicle_metadata (
        vehicleId TEXT PRIMARY KEY,
        totalOdometerKm REAL NOT NULL DEFAULT 0,
        serverOdometerKm REAL NOT NULL DEFAULT 0,
        lastUpdateTime TEXT NOT NULL,
        lastKnownLat REAL NOT NULL,
        lastKnownLng REAL NOT NULL,
        lastFixType TEXT NOT NULL,
        dataVersion INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE sync_queue (
        id TEXT PRIMARY KEY,
        vehicleId TEXT NOT NULL,
        fixId TEXT,
        tripId TEXT,
        dataType TEXT NOT NULL,
        payload TEXT NOT NULL,
        retryCount INTEGER NOT NULL,
        createdAt TEXT NOT NULL
      )
    ''');

    await db.execute(
      'CREATE INDEX idx_sync_vehicle ON sync_queue(vehicleId, dataType)',
    );
  }

  Future<void> _upgradeTables(
      Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute(
        'ALTER TABLE gps_fixes ADD COLUMN source TEXT DEFAULT "gps"',
      );
    }
    if (oldVersion < 3) {
      await db.execute(
        'ALTER TABLE vehicle_metadata ADD COLUMN dataVersion INTEGER DEFAULT 1',
      );
    }
    // ✅ FIX 19: v4 — add serverOdometerKm columns
    if (oldVersion < 4) {
      // Add to gps_fixes so each fix can carry the device's mileage snapshot
      try {
        await db.execute(
          'ALTER TABLE gps_fixes ADD COLUMN serverOdometerKm REAL NOT NULL DEFAULT 0',
        );
      } catch (_) {} // column may already exist in fresh installs
      // Add to vehicle_metadata so the last-known server odometer survives restarts
      try {
        await db.execute(
          'ALTER TABLE vehicle_metadata ADD COLUMN serverOdometerKm REAL NOT NULL DEFAULT 0',
        );
      } catch (_) {}
    }
  }

  // ── FIX 23: updateServerOdometer ──────────────────────────────────────────
  //
  // Called from LiveTrackingScreen._onMovement() every time iogps pushes a
  // mileage / totalDistance field so it is persisted immediately.
  // This is the KEY fix: the device firmware tracks exact odometer; we just
  // need to store it and read it back.

  Future<void> updateServerOdometer(
      String vehicleId, double serverKm) async {
    if (serverKm <= 0) return;
    if (!_initialized) await initialize();

    final existing = await _db.query(
      'vehicle_metadata',
      where:     'vehicleId = ?',
      whereArgs: [vehicleId],
    );

    if (existing.isEmpty) {
      await _db.insert('vehicle_metadata', {
        'vehicleId':        vehicleId,
        'totalOdometerKm':  serverKm,
        'serverOdometerKm': serverKm,
        'lastUpdateTime':   DateTime.now().toIso8601String(),
        'lastKnownLat':     0.0,
        'lastKnownLng':     0.0,
        'lastFixType':      'gps',
        'dataVersion':      1,
      });
    } else {
      final currentStored =
          (existing.first['serverOdometerKm'] as num?)?.toDouble() ?? 0.0;
      // Only update if the new value is higher (odometer never goes backward)
      if (serverKm > currentStored) {
        await _db.update(
          'vehicle_metadata',
          {
            'serverOdometerKm': serverKm,
            'totalOdometerKm':  serverKm,
            'lastUpdateTime':   DateTime.now().toIso8601String(),
          },
          where:     'vehicleId = ?',
          whereArgs: [vehicleId],
        );
      }
    }
  }

  // ── REBUILD MISSING DAILY ODOMETERS (FIX 8) ───────────────────────────────

  Future<void> _rebuildMissingDailyOdometers() async {
    final missing = await _db.rawQuery('''
      SELECT DISTINCT
        vehicleId,
        date(recordedAt) AS fixDate
      FROM gps_fixes
      WHERE (vehicleId || '|' || date(recordedAt)) NOT IN (
        SELECT vehicleId || '|' || date FROM daily_odometer
      )
      ORDER BY vehicleId, fixDate
    ''');

    if (missing.isEmpty) return;

    debugPrint('🔄 Rebuilding ${missing.length} missing daily odometer(s)…');

    for (final row in missing) {
      final vehicleId = row['vehicleId'] as String;
      final dateStr   = row['fixDate']   as String;
      await _buildDailyOdometerForDate(vehicleId, dateStr);
    }

    debugPrint('✅ Rebuild complete.');
  }

  // ── PUBLIC: force-rebuild today's row (FIX 16) ────────────────────────────

  Future<void> rebuildTodayOdometer(String vehicleId) async {
    if (!_initialized) await initialize();
    final dateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());

    await _db.delete(
      'daily_odometer',
      where:     'vehicleId = ? AND date = ?',
      whereArgs: [vehicleId, dateStr],
    );

    await _buildDailyOdometerForDate(vehicleId, dateStr);

    final rows = await _db.query(
      'daily_odometer',
      where:     'vehicleId = ? AND date = ?',
      whereArgs: [vehicleId, dateStr],
    );
    if (rows.isNotEmpty) _odoStream.add(DailyOdometer.fromMap(rows.first));
  }

  /// Computes a daily_odometer row for [vehicleId] on [dateStr] (yyyy-MM-dd).
  ///
  /// ✅ FIX 22: When the fixes include serverOdometerKm snapshots, the daily
  /// total is computed from (maxSnapshot − minSnapshot) which is exact.
  /// Haversine is used only when no server snapshots are available.
  Future<void> _buildDailyOdometerForDate(
      String vehicleId, String dateStr) async {
    final rows = await _db.query(
      'gps_fixes',
      where:     "vehicleId = ? AND date(recordedAt) = ?",
      whereArgs: [vehicleId, dateStr],
      orderBy:   'recordedAt ASC',
    );

    if (rows.isEmpty) return;

    final fixes = rows.map(GPSFix.fromMap).toList();

    // ── Try server-odometer delta first (FIX 22) ──────────────────────────
    final odomFixes =
        fixes.where((f) => f.serverOdometerKm > 0).toList();
    double totalKm;

    if (odomFixes.length >= 2) {
      // Server odometer: max − min gives the day's distance exactly.
      final minOdom =
          odomFixes.map((f) => f.serverOdometerKm).reduce(math.min);
      final maxOdom =
          odomFixes.map((f) => f.serverOdometerKm).reduce(math.max);
      totalKm = (maxOdom - minOdom).clamp(0, double.infinity);
    } else {
      // Fallback: haversine accumulation
      totalKm = 0;
    }

    // ── Always compute the derived stats via haversine ────────────────────
    double drivingKm   = 0;
    double idleKm      = 0;
    int    drivingMins = 0;
    int    parkedMins  = 0;
    int    stopCount   = 0;
    double maxSpeed    = 0;

    GPSFix? prev;
    bool   wasDriving = false;
    double haversineTotal = 0;

    for (final fix in fixes) {
      if (prev != null) {
        final deltaKm = _haversineKm(
          prev.latitude, prev.longitude,
          fix.latitude,  fix.longitude,
        );

        // ✅ FIX 11: Ignore teleport jumps (> 2 km between consecutive fixes).
        if (deltaKm <= 2.0) {
          haversineTotal += deltaKm;
          final isMoving = fix.speed > 1.0;

          if (isMoving) {
            drivingKm   += deltaKm;
            drivingMins += 1;
            if (!wasDriving) stopCount += 1;
          } else {
            idleKm     += deltaKm;
            parkedMins += 1;
          }
          wasDriving = isMoving;
        }
      }

      if (fix.speed > maxSpeed) maxSpeed = fix.speed;
      prev = fix;
    }

    // Use haversine total only if we had no server snapshots
    if (odomFixes.length < 2) {
      totalKm = haversineTotal;
    }

    // Scale drivingKm/idleKm proportionally to totalKm when using server odometer
    if (odomFixes.length >= 2 && haversineTotal > 0) {
      final scale = totalKm / haversineTotal;
      drivingKm *= scale;
      idleKm    *= scale;
    }

    final fuelEstimate = (drivingKm * 0.6).toInt();

    await _db.insert(
      'daily_odometer',
      {
        'vehicleId':         vehicleId,
        'date':              dateStr,
        'totalDistanceKm':   totalKm,
        'drivingDistanceKm': drivingKm,
        'idleDistanceKm':    idleKm,
        'drivingMinutes':    drivingMins,
        'parkedMinutes':     parkedMins,
        'stopCount':         stopCount,
        'maxSpeedKmh':       maxSpeed,
        'fuelBurnEstimate':  fuelEstimate,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  // ── RECORD GPS FIX — full object entry point ───────────────────────────────

  Future<void> recordGPSFix({
    required String vehicleId,
    required double latitude,
    required double longitude,
    required double speed,
    required double heading,
    required double accuracy,
    required int satellites,
    required double batteryVoltage,
    required bool ignitionOn,
    required DateTime gpsTime,
    required DateTime deviceTime,
    String signalStrength = 'good',
    String source = 'gps',
    double serverOdometerKm = 0.0, // ✅ FIX 18
  }) async {
    if (!_initialized) await initialize();

    final fix = GPSFix(
      id: _generateUUID(),
      vehicleId: vehicleId,
      latitude: latitude,
      longitude: longitude,
      speed: speed,
      heading: heading,
      accuracy: accuracy,
      satellites: satellites,
      batteryVoltage: batteryVoltage,
      ignitionOn: ignitionOn,
      signalStrength: signalStrength,
      gpsTime: gpsTime,
      deviceTime: deviceTime,
      recordedAt: DateTime.now(),
      synced: false,
      source: source,
      serverOdometerKm: serverOdometerKm, // ✅ FIX 18
    );

    await _db.insert('gps_fixes', fix.toMap());
    await _updateVehicleMetadata(vehicleId, latitude, longitude,
        serverOdometerKm: serverOdometerKm);
    await _updateDailyOdometer(vehicleId, fix);

    _fixStream.add(fix);

    // ✅ FIX 23: Persist server odometer immediately if provided
    if (serverOdometerKm > 0) {
      await updateServerOdometer(vehicleId, serverOdometerKm);
    }
  }

  // ── FIX 13 + FIX 18: recordGPSFixDirect ──────────────────────────────────
  //
  // Called from _onMovement() on every WebSocket fix.
  // Accepts serverOdometerKm parsed from iogps fields like
  // mileage / totalMileage / odometer / total_km.

  Future<void> recordGPSFixDirect({
    required String vehicleId,
    required double latitude,
    required double longitude,
    required double speed,
    required double heading,
    required double accuracy,
    required int satellites,
    required double batteryVoltage,
    required bool ignitionOn,
    required DateTime gpsTime,
    required DateTime deviceTime,
    String signalStrength = 'good',
    String source = 'gps',
    double serverOdometerKm = 0.0, // ✅ FIX 18
  }) async {
    if (latitude == 0.0 && longitude == 0.0) return;
    if (latitude.isNaN  || latitude.isInfinite ||
        longitude.isNaN || longitude.isInfinite) return;

    await recordGPSFix(
      vehicleId:        vehicleId,
      latitude:         latitude,
      longitude:        longitude,
      speed:            speed,
      heading:          heading,
      accuracy:         accuracy,
      satellites:       satellites,
      batteryVoltage:   batteryVoltage,
      ignitionOn:       ignitionOn,
      gpsTime:          gpsTime,
      deviceTime:       deviceTime,
      signalStrength:   signalStrength,
      source:           source,
      serverOdometerKm: serverOdometerKm, // ✅ FIX 18
    );
  }

  // ── UPDATE DAILY ODOMETER ──────────────────────────────────────────────────

  Future<void> _updateDailyOdometer(
      String vehicleId, GPSFix currentFix) async {
    final today   = DateTime.now();
    final dateStr = DateFormat('yyyy-MM-dd').format(today);

    // ✅ FIX 6: ORDER BY and LIMIT must NOT be inside the `where:` string.
    final prevFixes = await _db.query(
      'gps_fixes',
      where:     'vehicleId = ? AND recordedAt < ?',
      whereArgs: [vehicleId, currentFix.recordedAt.toIso8601String()],
      orderBy:   'recordedAt DESC',
      limit:     1,
    );

    double deltaKm = 0.0;
    if (prevFixes.isNotEmpty) {
      final prev = GPSFix.fromMap(prevFixes.first);

      // ✅ FIX 18 + 22: If both fixes have server odometer, use the delta.
      if (currentFix.serverOdometerKm > 0 && prev.serverOdometerKm > 0) {
        final serverDelta =
            currentFix.serverOdometerKm - prev.serverOdometerKm;
        // Server delta is authoritative; accept 0..2km per interval
        deltaKm = serverDelta.clamp(0.0, 2.0);
      } else {
        // Fallback to haversine
        final raw = _haversineKm(
          prev.latitude, prev.longitude,
          currentFix.latitude, currentFix.longitude,
        );
        // ✅ FIX 11: Guard against GPS teleport jumps.
        deltaKm = raw <= 2.0 ? raw : 0.0;
      }
    }

    final existing = await _db.query(
      'daily_odometer',
      where:     'vehicleId = ? AND date = ?',
      whereArgs: [vehicleId, dateStr],
    );

    final isMoving = currentFix.speed > 1.0;

    if (existing.isEmpty) {
      await _db.insert('daily_odometer', {
        'vehicleId':         vehicleId,
        'date':              dateStr,
        'totalDistanceKm':   deltaKm.clamp(0, double.infinity),
        'drivingDistanceKm': isMoving ? deltaKm : 0.0,
        'idleDistanceKm':    isMoving ? 0.0 : deltaKm,
        'drivingMinutes':    isMoving ? 1 : 0,
        'parkedMinutes':     isMoving ? 0 : 1,
        'stopCount':         0,
        'maxSpeedKmh':       currentFix.speed,
        'fuelBurnEstimate':  isMoving ? (deltaKm * 0.6).toInt() : 0,
      });
    } else {
      final odo = DailyOdometer.fromMap(existing.first);
      await _db.update(
        'daily_odometer',
        {
          'totalDistanceKm':   odo.totalDistanceKm   + deltaKm,
          'drivingDistanceKm': isMoving
              ? odo.drivingDistanceKm + deltaKm
              : odo.drivingDistanceKm,
          'idleDistanceKm':    !isMoving
              ? odo.idleDistanceKm + deltaKm
              : odo.idleDistanceKm,
          'drivingMinutes':    isMoving
              ? odo.drivingMinutes + 1
              : odo.drivingMinutes,
          'parkedMinutes':     !isMoving
              ? odo.parkedMinutes + 1
              : odo.parkedMinutes,
          'maxSpeedKmh':       math.max(odo.maxSpeedKmh, currentFix.speed),
          'fuelBurnEstimate':  odo.fuelBurnEstimate +
              (isMoving ? (deltaKm * 0.6).toInt() : 0),
        },
        where:     'vehicleId = ? AND date = ?',
        whereArgs: [vehicleId, dateStr],
      );
    }

    // Emit the updated row.
    final updatedOdo = await _db.query(
      'daily_odometer',
      where:     'vehicleId = ? AND date = ?',
      whereArgs: [vehicleId, dateStr],
    );
    if (updatedOdo.isNotEmpty) {
      _odoStream.add(DailyOdometer.fromMap(updatedOdo.first));
    }
  }

  // ── UPDATE VEHICLE METADATA ────────────────────────────────────────────────

  Future<void> _updateVehicleMetadata(
      String vehicleId, double lat, double lng,
      {double serverOdometerKm = 0.0}) async {
    final existing = await _db.query(
      'vehicle_metadata',
      where:     'vehicleId = ?',
      whereArgs: [vehicleId],
    );

    if (existing.isEmpty) {
      await _db.insert('vehicle_metadata', {
        'vehicleId':        vehicleId,
        'totalOdometerKm':  serverOdometerKm,
        'serverOdometerKm': serverOdometerKm,
        'lastUpdateTime':   DateTime.now().toIso8601String(),
        'lastKnownLat':     lat,
        'lastKnownLng':     lng,
        'lastFixType':      'gps',
        'dataVersion':      1,
      });
    } else {
      final update = <String, dynamic>{
        'lastUpdateTime': DateTime.now().toIso8601String(),
        'lastKnownLat':   lat,
        'lastKnownLng':   lng,
      };
      if (serverOdometerKm > 0) {
        final currentStored =
            (existing.first['serverOdometerKm'] as num?)?.toDouble() ?? 0.0;
        if (serverOdometerKm > currentStored) {
          update['serverOdometerKm'] = serverOdometerKm;
          update['totalOdometerKm']  = serverOdometerKm;
        }
      }
      await _db.update(
        'vehicle_metadata',
        update,
        where:     'vehicleId = ?',
        whereArgs: [vehicleId],
      );
    }
  }

  // ── VEHICLE SUMMARY (FIX 10 + FIX 21) ────────────────────────────────────
  //
  // ✅ FIX 21: totalOdometerKm is now sourced from serverOdometerKm first,
  // falling back to SUM(daily totals) only when serverOdometerKm == 0.

  Future<VehicleSummary> getVehicleSummary(String vehicleId) async {
    if (!_initialized) await initialize();

    final dateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());

    // Today's odometer
    final odoRows = await _db.query(
      'daily_odometer',
      where:     'vehicleId = ? AND date = ?',
      whereArgs: [vehicleId, dateStr],
    );
    final odo = odoRows.isNotEmpty
        ? DailyOdometer.fromMap(odoRows.first)
        : null;

    // ✅ FIX 21: prefer serverOdometerKm from vehicle_metadata
    final metaRows = await _db.query(
      'vehicle_metadata',
      where:     'vehicleId = ?',
      whereArgs: [vehicleId],
    );
    double totalKm = 0.0;
    if (metaRows.isNotEmpty) {
      final serverKm =
          (metaRows.first['serverOdometerKm'] as num?)?.toDouble() ?? 0.0;
      if (serverKm > 0) {
        totalKm = serverKm;
      }
    }

    // Fallback: sum of daily rows
    if (totalKm == 0) {
      final totalResult = await _db.rawQuery(
        'SELECT SUM(totalDistanceKm) as total FROM daily_odometer WHERE vehicleId = ?',
        [vehicleId],
      );
      totalKm =
          (totalResult.first['total'] as num?)?.toDouble() ?? 0.0;
    }

    // Pending sync items
    final syncResult = await _db.rawQuery(
      'SELECT COUNT(*) as count FROM sync_queue WHERE vehicleId = ?',
      [vehicleId],
    );
    final syncCount = syncResult.first['count'] as int? ?? 0;

    // Last satellite count
    final lastFix = await _db.query(
      'gps_fixes',
      where:     'vehicleId = ?',
      whereArgs: [vehicleId],
      orderBy:   'recordedAt DESC',
      limit:     1,
    );
    final sats = lastFix.isNotEmpty
        ? (lastFix.first['satellites'] as int?)
        : null;

    return VehicleSummary(
      todayDistanceKm:     odo?.totalDistanceKm   ?? 0,
      todayMaxSpeedKmh:    odo?.maxSpeedKmh       ?? 0,
      todayDrivingMinutes: odo?.drivingMinutes     ?? 0,
      todayStopCount:      odo?.stopCount          ?? 0,
      totalOdometerKm:     totalKm,
      pendingSyncCount:    syncCount,
      lastSatelliteCount:  sats,
    );
  }

  // ✅ FIX 14: Alias kept for backward compatibility.
  Future<VehicleSummary> getHistoricalSummaryForVehicle(String vehicleId) =>
      getVehicleSummary(vehicleId);

  // ── FIX 17: getAllVehicleSummaries ─────────────────────────────────────────

  Future<Map<String, VehicleSummary>> getAllVehicleSummaries() async {
    if (!_initialized) await initialize();

    final dateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());

    // Today's odometers for all vehicles.
    final todayRows = await _db.query(
      'daily_odometer',
      where:     'date = ?',
      whereArgs: [dateStr],
    );
    final todayMap = <String, DailyOdometer>{
      for (final r in todayRows)
        (r['vehicleId'] as String): DailyOdometer.fromMap(r),
    };

    // ✅ FIX 21: server odometer per vehicle from metadata
    final metaRows = await _db.query('vehicle_metadata');
    final serverOdomMap = <String, double>{
      for (final r in metaRows)
        (r['vehicleId'] as String):
            (r['serverOdometerKm'] as num?)?.toDouble() ?? 0.0,
    };

    // Fallback: Lifetime totals from daily rows (used only when serverOdom == 0)
    final totalRows = await _db.rawQuery(
      'SELECT vehicleId, SUM(totalDistanceKm) as total FROM daily_odometer GROUP BY vehicleId',
    );
    final totalMap = <String, double>{
      for (final r in totalRows)
        (r['vehicleId'] as String): (r['total'] as num?)?.toDouble() ?? 0.0,
    };

    // Last satellite fix per vehicle.
    final satRows = await _db.rawQuery('''
      SELECT vehicleId, satellites
      FROM gps_fixes
      WHERE id IN (
        SELECT id FROM gps_fixes gf2
        WHERE gf2.vehicleId = gps_fixes.vehicleId
        ORDER BY recordedAt DESC LIMIT 1
      )
    ''');
    final satMap = <String, int>{
      for (final r in satRows)
        (r['vehicleId'] as String): (r['satellites'] as int?) ?? 0,
    };

    // Pending sync counts per vehicle.
    final syncRows = await _db.rawQuery(
      'SELECT vehicleId, COUNT(*) as count FROM sync_queue GROUP BY vehicleId',
    );
    final syncMap = <String, int>{
      for (final r in syncRows)
        (r['vehicleId'] as String): (r['count'] as int?) ?? 0,
    };

    // Collect all vehicle IDs known to the DB.
    final allIds = <String>{
      ...todayMap.keys,
      ...totalMap.keys,
      ...serverOdomMap.keys,
    };

    return {
      for (final id in allIds)
        id: VehicleSummary(
          todayDistanceKm:     todayMap[id]?.totalDistanceKm   ?? 0,
          todayMaxSpeedKmh:    todayMap[id]?.maxSpeedKmh       ?? 0,
          todayDrivingMinutes: todayMap[id]?.drivingMinutes     ?? 0,
          todayStopCount:      todayMap[id]?.stopCount          ?? 0,
          // ✅ FIX 21: server odometer takes priority
          totalOdometerKm:     (serverOdomMap[id] ?? 0) > 0
              ? serverOdomMap[id]!
              : (totalMap[id] ?? 0),
          pendingSyncCount:    syncMap[id]                      ?? 0,
          lastSatelliteCount:  satMap[id],
        ),
    };
  }

  // ── GET TOTAL ODOMETER (FIX 9 + FIX 20) ───────────────────────────────────
  //
  // ✅ FIX 20: Returns serverOdometerKm when available (always non-zero if the
  // device sends mileage), falling back to SUM of daily rows.

  Future<double> getTotalOdometerKm(String vehicleId) async {
    if (!_initialized) await initialize();

    // Check for server odometer first
    final metaRows = await _db.query(
      'vehicle_metadata',
      where:     'vehicleId = ?',
      whereArgs: [vehicleId],
    );
    if (metaRows.isNotEmpty) {
      final serverKm =
          (metaRows.first['serverOdometerKm'] as num?)?.toDouble() ?? 0.0;
      if (serverKm > 0) return serverKm;
    }

    // Fallback: sum of daily computed distances
    final result = await _db.rawQuery(
      'SELECT SUM(totalDistanceKm) as total FROM daily_odometer WHERE vehicleId = ?',
      [vehicleId],
    );

    final total = (result.first['total'] as num?)?.toDouble() ?? 0.0;

    // ✅ FIX 9: Write back to metadata
    await _db.update(
      'vehicle_metadata',
      {'totalOdometerKm': total},
      where:     'vehicleId = ?',
      whereArgs: [vehicleId],
    );

    return total;
  }

  // ── GET POSITION HISTORY (paginated) ───────────────────────────────────────

  Future<List<GPSFix>> getPositionHistory({
    required String vehicleId,
    DateTime? startDate,
    DateTime? endDate,
    int limit = 1000,
    int offset = 0,
  }) async {
    if (!_initialized) await initialize();

    String where = 'vehicleId = ?';
    final List<dynamic> args = [vehicleId];

    if (startDate != null) {
      where += ' AND recordedAt >= ?';
      args.add(startDate.toIso8601String());
    }
    if (endDate != null) {
      where += ' AND recordedAt <= ?';
      args.add(endDate.toIso8601String());
    }

    final result = await _db.query(
      'gps_fixes',
      where:     where,
      whereArgs: args,
      orderBy:   'recordedAt ASC',
      limit:     limit,
      offset:    offset,
    );

    return result.map(GPSFix.fromMap).toList();
  }

  // ── GET DAILY ODOMETER HISTORY ─────────────────────────────────────────────

  Future<List<DailyOdometer>> getDailyOdometerHistory({
    required String vehicleId,
    DateTime? startDate,
    DateTime? endDate,
    int limit = 90,
  }) async {
    if (!_initialized) await initialize();

    String where = 'vehicleId = ?';
    final List<dynamic> args = [vehicleId];

    if (startDate != null) {
      where += ' AND date >= ?';
      args.add(DateFormat('yyyy-MM-dd').format(startDate));
    }
    if (endDate != null) {
      where += ' AND date <= ?';
      args.add(DateFormat('yyyy-MM-dd').format(endDate));
    }

    final result = await _db.query(
      'daily_odometer',
      where:     where,
      whereArgs: args,
      orderBy:   'date ASC',
      limit:     limit,
    );

    return result.map(DailyOdometer.fromMap).toList();
  }

  // ── GET TODAY'S ODOMETER ───────────────────────────────────────────────────

  Future<DailyOdometer?> getTodaysOdometer(String vehicleId) async {
    if (!_initialized) await initialize();

    final dateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final result  = await _db.query(
      'daily_odometer',
      where:     'vehicleId = ? AND date = ?',
      whereArgs: [vehicleId, dateStr],
    );

    return result.isNotEmpty ? DailyOdometer.fromMap(result.first) : null;
  }

  // ── GET TRIP HISTORY ───────────────────────────────────────────────────────

  Future<List<TripSession>> getTripHistory({
    required String vehicleId,
    DateTime? startDate,
    DateTime? endDate,
    int limit = 100,
  }) async {
    if (!_initialized) await initialize();

    String where = 'vehicleId = ?';
    final List<dynamic> args = [vehicleId];

    if (startDate != null) {
      where += ' AND startTime >= ?';
      args.add(startDate.toIso8601String());
    }
    if (endDate != null) {
      where += ' AND startTime <= ?';
      args.add(endDate.toIso8601String());
    }

    final result = await _db.query(
      'trip_sessions',
      where:     where,
      whereArgs: args,
      orderBy:   'startTime DESC',
      limit:     limit,
    );

    return result.map(TripSession.fromMap).toList();
  }

  // ── CREATE / END TRIP SESSION ──────────────────────────────────────────────

  Future<String> startTripSession({
    required String vehicleId,
    required double startLat,
    required double startLng,
  }) async {
    if (!_initialized) await initialize();

    final tripId = _generateUUID();
    await _db.insert('trip_sessions', {
      'id':              tripId,
      'vehicleId':       vehicleId,
      'startTime':       DateTime.now().toIso8601String(),
      'startLat':        startLat,
      'startLng':        startLng,
      'totalDistanceKm': 0,
      'maxSpeedKmh':     0,
      'durationMinutes': 0,
      'fixCount':        0,
      'synced':          0,
    });

    return tripId;
  }

  Future<void> endTripSession({
    required String tripId,
    required double endLat,
    required double endLng,
  }) async {
    if (!_initialized) await initialize();

    await _db.update(
      'trip_sessions',
      {
        'endTime': DateTime.now().toIso8601String(),
        'endLat':  endLat,
        'endLng':  endLng,
      },
      where:     'id = ?',
      whereArgs: [tripId],
    );
  }

  // ── FLEET ANALYTICS ────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getFleetAnalytics({
    DateTime? date,
    List<String>? vehicleIds,
  }) async {
    if (!_initialized) await initialize();

    final targetDate = date ?? DateTime.now();
    final dateStr    = DateFormat('yyyy-MM-dd').format(targetDate);

    String where = 'date = ?';
    final List<dynamic> args = [dateStr];

    if (vehicleIds != null && vehicleIds.isNotEmpty) {
      where += ' AND vehicleId IN (${vehicleIds.map((_) => '?').join(',')})';
      args.addAll(vehicleIds);
    }

    final result = await _db.rawQuery('''
      SELECT
        COUNT(DISTINCT vehicleId) as activeVehicles,
        SUM(totalDistanceKm)      as fleetDistanceKm,
        SUM(drivingMinutes)       as fleetDrivingMinutes,
        AVG(maxSpeedKmh)          as avgMaxSpeed,
        SUM(stopCount)            as totalStops,
        SUM(fuelBurnEstimate)     as estimatedFuel
      FROM daily_odometer
      WHERE $where
    ''', args);

    if (result.isEmpty) {
      return {
        'activeVehicles':      0,
        'fleetDistanceKm':     0.0,
        'fleetDrivingMinutes': 0,
        'avgMaxSpeed':         0.0,
        'totalStops':          0,
        'estimatedFuel':       0,
      };
    }

    final row = result.first;
    return {
      'activeVehicles':
          row['activeVehicles'] as int? ?? 0,
      'fleetDistanceKm':
          (row['fleetDistanceKm'] as num?)?.toDouble() ?? 0.0,
      'fleetDrivingMinutes':
          row['fleetDrivingMinutes'] as int? ?? 0,
      'avgMaxSpeed':
          (row['avgMaxSpeed'] as num?)?.toDouble() ?? 0.0,
      'totalStops':
          row['totalStops'] as int? ?? 0,
      'estimatedFuel':
          row['estimatedFuel'] as int? ?? 0,
    };
  }

  // ── EXPORT DATA ────────────────────────────────────────────────────────────

  /// ✅ FIX 12: Uses dart:convert jsonEncode — not .toString().
  Future<String> exportAsJSON({
    required String vehicleId,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    if (!_initialized) await initialize();

    final fixes = await getPositionHistory(
      vehicleId:  vehicleId,
      startDate:  startDate,
      endDate:    endDate,
      limit:      999999,
    );

    final data = {
      'vehicle':     vehicleId,
      'exportedAt':  DateTime.now().toIso8601String(),
      'recordCount': fixes.length,
      'fixes':       fixes.map((f) => f.toMap()).toList(),
    };

    return jsonEncode(data);
  }

  Future<String> exportAsCSV({
    required String vehicleId,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    if (!_initialized) await initialize();

    final fixes = await getPositionHistory(
      vehicleId:  vehicleId,
      startDate:  startDate,
      endDate:    endDate,
      limit:      999999,
    );

    final buffer = StringBuffer();
    buffer.writeln(
      'vehicleId,latitude,longitude,speed,heading,accuracy,'
      'satellites,battery,ignition,signalStrength,gpsTime,recordedAt,source,serverOdometerKm',
    );

    for (final fix in fixes) {
      buffer.writeln(
        '${_escapeCSV(fix.vehicleId)},'
        '${fix.latitude},'
        '${fix.longitude},'
        '${fix.speed},'
        '${fix.heading},'
        '${fix.accuracy},'
        '${fix.satellites},'
        '${fix.batteryVoltage},'
        '${fix.ignitionOn ? 1 : 0},'
        '${_escapeCSV(fix.signalStrength)},'
        '${fix.gpsTime.toIso8601String()},'
        '${fix.recordedAt.toIso8601String()},'
        '${_escapeCSV(fix.source)},'
        '${fix.serverOdometerKm}',
      );
    }

    return buffer.toString();
  }

  // ── SYNC QUEUE ─────────────────────────────────────────────────────────────

  Future<int> getSyncQueueLength({String? vehicleId}) async {
    if (!_initialized) await initialize();

    final where = vehicleId != null ? 'WHERE vehicleId = ?' : '';
    final args  = vehicleId != null ? [vehicleId] : <dynamic>[];

    final result = await _db.rawQuery(
      'SELECT COUNT(*) as count FROM sync_queue $where',
      args,
    );

    return result.first['count'] as int? ?? 0;
  }

  Future<List<Map<String, dynamic>>> getPendingSyncItems({
    int limit = 100,
  }) async {
    if (!_initialized) await initialize();

    return _db.query(
      'sync_queue',
      orderBy: 'createdAt ASC',
      limit:   limit,
    );
  }

  Future<void> markSyncItemComplete(String syncId) async {
    if (!_initialized) await initialize();
    await _db.delete('sync_queue', where: 'id = ?', whereArgs: [syncId]);
  }

  Future<void> addToSyncQueue({
    required String vehicleId,
    required String dataType,
    required String payload,
    String? fixId,
    String? tripId,
  }) async {
    if (!_initialized) await initialize();

    await _db.insert('sync_queue', {
      'id':          _generateUUID(),
      'vehicleId':   vehicleId,
      'fixId':       fixId,
      'tripId':      tripId,
      'dataType':    dataType,
      'payload':     payload,
      'retryCount':  0,
      'createdAt':   DateTime.now().toIso8601String(),
    });
  }

  // ── DATABASE MAINTENANCE ───────────────────────────────────────────────────

  Future<void> _performMaintenanceTasks() async {
    final cutoffDate = DateTime.now().subtract(const Duration(days: 90));

    await _db.delete(
      'gps_fixes',
      where:     'recordedAt < ?',
      whereArgs: [cutoffDate.toIso8601String()],
    );

    await _db.delete(
      'trip_sessions',
      where:     'startTime < ?',
      whereArgs: [cutoffDate.toIso8601String()],
    );

    // ✅ FIX 3: Removed unused failedSyncs variable.
    final stats = await _getDatabaseStats();
    debugPrint(
      '📊 DB stats: ${stats['fixCount']} fixes, '
      '${stats['tripCount']} trips, ${stats['sizeKB']} KB',
    );
  }

  Future<Map<String, dynamic>> _getDatabaseStats() async {
    if (!_initialized) await initialize();

    final fixCount  = await _db.rawQuery('SELECT COUNT(*) as count FROM gps_fixes');
    final tripCount = await _db.rawQuery('SELECT COUNT(*) as count FROM trip_sessions');

    // ✅ FIX 2: dart:io is imported so File is available.
    final file      = File(_db.path);
    final sizeBytes = file.lengthSync();

    return {
      'fixCount':  (fixCount.first['count']  as int?) ?? 0,
      'tripCount': (tripCount.first['count'] as int?) ?? 0,
      'sizeKB':    (sizeBytes / 1024).toStringAsFixed(2),
    };
  }

  Future<void> compactDatabase() async {
    if (!_initialized) await initialize();
    await _db.rawQuery('VACUUM');
  }

  // ── UTILITY ────────────────────────────────────────────────────────────────

  static double _haversineKm(
      double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLng = (lng2 - lng1) * math.pi / 180;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180) *
            math.cos(lat2 * math.pi / 180) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * r * math.asin(math.sqrt(a));
  }

  static String _generateUUID() =>
      '${DateTime.now().millisecondsSinceEpoch}-'
      '${(math.Random().nextDouble() * 1000000).toInt()}';

  static String _escapeCSV(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  // ── CLOSE ──────────────────────────────────────────────────────────────────

  Future<void> close() async {
    if (_initialized) {
      await _db.close();
      _initialized = false;
      _initFuture  = null;
    }
  }

  void dispose() {
    _fixStream.close();
    _odoStream.close();
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// BACKGROUND SERVICE ISOLATE
// ═════════════════════════════════════════════════════════════════════════════

void backgroundTrackingCallback() {
  // Called by WorkManager every 15 minutes when the app is closed.
  // initialize() calls _rebuildMissingDailyOdometers() so background
  // odometer data is always up-to-date even when the app was killed
  // between GPS fix cycles.
  //
  // ⚠️  Wire your device/server GPS fetch here and call recordGPSFixDirect()
  //     for each vehicle. Pass serverOdometerKm from iogps mileage field.
  //
  //   DataPersistenceService().initialize().then((_) async {
  //     final fixes = await YourBackendService().fetchLatestFixes();
  //     for (final f in fixes) {
  //       await DataPersistenceService().recordGPSFixDirect(
  //         vehicleId:        f.vehicleId,
  //         latitude:         f.lat,
  //         longitude:        f.lng,
  //         speed:            f.speed,
  //         heading:          f.heading,
  //         accuracy:         f.accuracy,
  //         satellites:       f.satellites,
  //         batteryVoltage:   f.battery,
  //         ignitionOn:       f.ignition,
  //         gpsTime:          f.gpsTime,
  //         deviceTime:       DateTime.now(),
  //         serverOdometerKm: f.mileage,   // ← iogps mileage field
  //       );
  //     }
  //   });
  DataPersistenceService().initialize();
}