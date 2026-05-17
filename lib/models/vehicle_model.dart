// lib/models/vehicle_model.dart
// =============================================================================
// NVIQ Vehicle Model — v2.9
//
// BUG FIXES vs v2.8:
//
//   FIX-22: Added `ownerId` field to VehicleModel.
//         fleet_provider.dart (FIX-G/I) references v.ownerId in the
//         socket.onInitialData handler to filter out foreign vehicles.
//         Without this field the app fails to compile.
//         ownerId is parsed from fromMap() ('ownerId' key), persisted
//         in toMap(), and forwarded by copyWith() and copyWithAnalytics().
//
// PREVIOUS FIXES (v2.8) — unchanged:
//   FIX-20: gpsAccuracy getter now returns a real value (not null).
//   FIX-21: All GPS-time alias getters now return lastGpsTime (not null).
//
// PREVIOUS FIXES (v2.7 / DA series) — unchanged:
//   FIX-DA-1 : DailyAnalytics.todayDistanceKm as a real field
//   FIX-DA-2 : DailyAnalytics alias getters (dailyDistance, distanceToday, etc.)
//   FIX-DA-3 : DailyAnalytics.fromMap reads every backend field name variant
//   FIX-DA-4 : VehicleModel.todayDistanceKm getter → todayKmValue
// =============================================================================

import 'package:flutter/material.dart';

class VehicleConfig {
  static const double maxSpeed               = 300.0;
  static const int    onlineThresholdSeconds = 300;
  static const bool   debug = bool.fromEnvironment(
      'VEHICLE_DEBUG', defaultValue: false);
}

enum VehicleStatus { moving, idle, parked, offline, towing, unknown }
enum VehicleType   { car, truck, bike, auto, bus, van, ambulance, tractor, unknown }

// -----------------------------------------------------------------------------
// DAILY ANALYTICS
// -----------------------------------------------------------------------------
class DailyAnalytics {
  /// Distance driven TODAY since midnight (km).
  final double todayDistanceKm;

  /// Cumulative lifetime odometer (km).
  final double totalDistanceKm;

  final double engineHours;
  final double idleHours;
  final double runningHours;
  final double maxSpeed;
  final double avgSpeed;
  final int    tripCount;

  const DailyAnalytics({
    this.todayDistanceKm = 0.0,
    this.totalDistanceKm = 0.0,
    this.engineHours     = 0.0,
    this.idleHours       = 0.0,
    this.runningHours    = 0.0,
    this.maxSpeed        = 0.0,
    this.avgSpeed        = 0.0,
    this.tripCount       = 0,
  });

  // Alias getters
  double get dailyDistance    => todayDistanceKm;
  double get distanceToday    => todayDistanceKm;
  double get odometer         => totalDistanceKm;
  double get odometerKm       => totalDistanceKm;
  double get totalEngineHours => engineHours;

  factory DailyAnalytics.fromMap(Map<String, dynamic> m) {
    double readDouble(List<String> keys) {
      for (final k in keys) {
        final v = m[k];
        if (v == null) continue;
        if (v is num) return v.toDouble();
        final p = double.tryParse(v.toString());
        if (p != null && p > 0) return p;
      }
      return 0.0;
    }

    int readInt(String k) {
      final v = m[k];
      if (v == null) return 0;
      if (v is int) return v;
      if (v is num) return v.toInt();
      return int.tryParse(v.toString()) ?? 0;
    }

    final todayKm = readDouble(const [
      'todayDistanceKm', 'todayDistance', 'today_distance_km', 'today_distance',
      'today_km', 'dailyDistance', 'daily_distance', 'daily_distance_km',
      'distanceToday', 'distance_today', 'dayDistance', 'day_distance',
      'mileageToday', 'mileage_today',
    ]);

    final totalKm = readDouble(const [
      'totalDistanceKm', 'totalDistance', 'total_distance_km', 'total_distance',
      'distance', 'odometer', 'odometerKm', 'odometer_km', 'odo',
      'totalMileage', 'total_mileage', 'totalKm', 'total_km',
    ]);

    final engHrs = readDouble(const [
      'engineHours', 'engine_hours', 'totalEngineHours', 'total_engine_hours',
      'runningHours', 'running_hours', 'engineHoursToday', 'engine_hours_today',
      'hourMeter', 'hour_meter', 'accTime', 'acc_time',
    ]);

    return DailyAnalytics(
      todayDistanceKm: todayKm,
      totalDistanceKm: totalKm,
      engineHours:     engHrs,
      idleHours:    readDouble(const ['idleHours',    'idle_hours',    'idleTime']),
      runningHours: readDouble(const ['runningHours', 'running_hours']),
      maxSpeed:     readDouble(const ['maxSpeed',     'max_speed',     'maxSpeedKmh']),
      avgSpeed:     readDouble(const ['avgSpeed',     'avg_speed',     'avgSpeedKmh']),
      tripCount:    readInt('tripCount'),
    );
  }

  DailyAnalytics copyWith({
    double? todayDistanceKm,
    double? totalDistanceKm,
    double? engineHours,
    double? idleHours,
    double? runningHours,
    double? maxSpeed,
    double? avgSpeed,
    int?    tripCount,
  }) =>
      DailyAnalytics(
        todayDistanceKm: todayDistanceKm ?? this.todayDistanceKm,
        totalDistanceKm: totalDistanceKm ?? this.totalDistanceKm,
        engineHours:     engineHours     ?? this.engineHours,
        idleHours:       idleHours       ?? this.idleHours,
        runningHours:    runningHours    ?? this.runningHours,
        maxSpeed:        maxSpeed        ?? this.maxSpeed,
        avgSpeed:        avgSpeed        ?? this.avgSpeed,
        tripCount:       tripCount       ?? this.tripCount,
      );

  Map<String, dynamic> toMap() => {
    'todayDistanceKm': todayDistanceKm,
    'totalDistanceKm': totalDistanceKm,
    'engineHours':     engineHours,
    'idleHours':       idleHours,
    'runningHours':    runningHours,
    'maxSpeed':        maxSpeed,
    'avgSpeed':        avgSpeed,
    'tripCount':       tripCount,
  };
}

// ── Last Known Location ───────────────────────────────────────────────────────
class LastKnownLocation {
  final double?   latitude;
  final double?   longitude;
  final double?   speed;
  final double?   heading;
  final double?   altitude;
  final double?   voltage;
  final double?   odometer;
  final String?   address;
  final DateTime? timestamp;

  const LastKnownLocation({
    this.latitude,
    this.longitude,
    this.speed,
    this.heading,
    this.altitude,
    this.voltage,
    this.odometer,
    this.address,
    this.timestamp,
  });

  bool get hasCoords =>
      latitude  != null && longitude != null &&
      !(latitude == 0.0 && longitude == 0.0);

  factory LastKnownLocation.fromMap(Map<String, dynamic> m) {
    return LastKnownLocation(
      latitude:  _d(m['latitude']  ?? m['lat']),
      longitude: _d(m['longitude'] ?? m['lng']),
      speed:     _d(m['speed']),
      heading:   _d(m['heading']),
      altitude:  _d(m['altitude']),
      voltage:   _d(m['voltage']),
      odometer:  _d(m['odometer']),
      address:   m['address']?.toString(),
      timestamp: _t(m['timestamp']),
    );
  }

  Map<String, dynamic> toMap() => {
    'latitude':  latitude,
    'longitude': longitude,
    'speed':     speed,
    'heading':   heading,
    'altitude':  altitude,
    'voltage':   voltage,
    'odometer':  odometer,
    'address':   address,
    'timestamp': timestamp?.toIso8601String(),
  };

  static double? _d(dynamic v) =>
      v == null ? null : (v is num ? v.toDouble() : double.tryParse(v.toString()));

  static DateTime? _t(dynamic v) {
    try { return v == null ? null : DateTime.parse(v.toString()).toUtc(); }
    catch (_) { return null; }
  }
}

// ── VehicleModel ──────────────────────────────────────────────────────────────
@immutable
class VehicleModel {
  final String      id;
  final String      name;
  final VehicleType type;

  final String? vehicleReg;
  final String? pocName;
  final String? pocContact;

  final double? lat;
  final double? lng;

  final double speed;
  final double fuel;
  final double heading;

  final VehicleStatus status;
  final DateTime      lastUpdate;
  final double?       batteryLevel;
  final bool          gpsSignal;
  final String?       location;
  final bool          isLive;
  final bool          isOnline;
  final DateTime?     lastOnlineAt;
  final String?       offlineDuration;
  final LastKnownLocation? lastKnownLocation;

  final String?   formattedLocationStr;
  final DateTime? lastGpsTime;

  // Device telemetry
  final double? batteryVoltage;
  final bool?   ignitionOn;
  final int?    satellites;

  // FIX-20: gpsAccuracyM stores the real accuracy value parsed from the backend.
  final double? gpsAccuracyM;

  final String? imei;
  final String? simCard;
  final String? vin;

  // FIX-22: ownerId — the NVIQ user ID this vehicle belongs to.
  // Populated from the backend payload ('ownerId' key) and used by
  // fleet_provider.dart to filter out foreign vehicles from socket broadcasts.
  final String? ownerId;

  // Analytics
  final double? todayKmValue;
  final double? engineHoursValue;
  final double? idleHoursValue;
  final double? runningHoursValue;
  final double? maxSpeedValue;
  final double? avgSpeedValue;
  final int?    tripCountValue;

  // liveAddress — runtime-only, never from backend
  final String? liveAddress;

  const VehicleModel({
    required this.id,
    required this.name,
    required this.type,
    required this.lat,
    required this.lng,
    required this.speed,
    required this.fuel,
    required this.heading,
    required this.status,
    required this.lastUpdate,
    required this.isOnline,
    this.vehicleReg,
    this.pocName,
    this.pocContact,
    this.batteryLevel,
    this.gpsSignal         = true,
    this.location,
    this.isLive            = false,
    this.lastOnlineAt,
    this.offlineDuration,
    this.lastKnownLocation,
    this.formattedLocationStr,
    this.lastGpsTime,
    this.batteryVoltage,
    this.ignitionOn,
    this.satellites,
    this.gpsAccuracyM,
    this.imei,
    this.simCard,
    this.vin,
    this.ownerId,           // FIX-22
    this.liveAddress,
    this.todayKmValue,
    this.engineHoursValue,
    this.idleHoursValue,
    this.runningHoursValue,
    this.maxSpeedValue,
    this.avgSpeedValue,
    this.tripCountValue,
  });

  // ── Display getters ───────────────────────────────────────────────────────

  String get displayName      => vehicleReg ?? name;
  String get displayDriver    => pocName ?? 'No Driver';
  String get vehicleTypeKey   => type.name;
  String get vehicleTypeLabel => type.name.toUpperCase();
  Object? get plateNumber     => vehicleReg;

  String get displayContact =>
      (pocContact != null && pocContact!.trim().isNotEmpty) ? pocContact!.trim() : '';

  bool _isUsableCoord(double? v) => v != null && v != 0.0;

  double? get displayLat {
    if (_isUsableCoord(lat)) return lat;
    if (lastKnownLocation?.hasCoords == true) return lastKnownLocation!.latitude;
    return null;
  }

  double? get displayLng {
    if (_isUsableCoord(lng)) return lng;
    if (lastKnownLocation?.hasCoords == true) return lastKnownLocation!.longitude;
    return null;
  }

  bool get hasLocation => displayLat != null && displayLng != null;

  String get offlineLabel {
    if (isOnline) return 'Online';
    if (offlineDuration != null) return 'Offline $offlineDuration';
    if (lastOnlineAt != null) {
      final d = DateTime.now().difference(lastOnlineAt!);
      if (d.inDays    > 0) return 'Offline ${d.inDays}d ${d.inHours.remainder(24)}h';
      if (d.inHours   > 0) return 'Offline ${d.inHours}h ${d.inMinutes.remainder(60)}m';
      if (d.inMinutes > 0) return 'Offline ${d.inMinutes}m';
      return 'Offline just now';
    }
    return 'Offline';
  }

  String get voltageLabel {
    final v = batteryVoltage ?? lastKnownLocation?.voltage;
    return v != null ? '${v.toStringAsFixed(1)}V' : '--';
  }

  String get odometerLabel {
    final o = lastKnownLocation?.odometer;
    return o != null ? '${o.toStringAsFixed(0)} KM' : '--';
  }

  String get lastSeenLabel {
    final t = lastGpsTime ?? lastKnownLocation?.timestamp ?? lastOnlineAt;
    if (t == null) return 'Never';
    final d = DateTime.now().difference(t);
    if (d.inSeconds < 10) return 'just now';
    if (d.inMinutes < 1)  return '${d.inSeconds}s ago';
    if (d.inHours   < 1)  return '${d.inMinutes}m ago';
    if (d.inDays    < 1)  return '${d.inHours}h ago';
    return '${d.inDays}d ago';
  }

  String get lastUpdateAgo {
    final d = DateTime.now().difference(lastUpdate);
    if (d.inSeconds < 10) return 'just now';
    if (d.inMinutes < 1)  return '${d.inSeconds}s ago';
    if (d.inHours   < 1)  return '${d.inMinutes}m ago';
    if (d.inDays    < 1)  return '${d.inHours}h ago';
    return '${d.inDays}d ago';
  }

  // ── Analytics convenience getters ─────────────────────────────────────────

  double get todayDistanceKm  => todayKmValue      ?? 0.0;
  double get engineHours      => engineHoursValue  ?? 0.0;
  double get idleHours        => idleHoursValue    ?? 0.0;
  double get runningHours     => runningHoursValue ?? 0.0;
  double get maxSpeed         => maxSpeedValue     ?? 0.0;
  double get avgSpeed         => avgSpeedValue     ?? 0.0;
  int    get tripCount        => tripCountValue    ?? 0;
  int    get alertCount       => 0;
  int    get gpsSatellites    => satellites        ?? 0;
  int    get todayMaxSpeedKmh => maxSpeedValue?.toInt() ?? 0;

  // ── FIX-20: gpsAccuracy — real value, not null ────────────────────────────
  //
  // live_tracking_screen._seedStates() and _onMovement() both call:
  //   final seedAccuracy = (v.gpsAccuracy != null && v.gpsAccuracy! > 0)
  //       ? v.gpsAccuracy! : 20.0;
  //
  // Previously gpsAccuracy always returned null, so the Kalman filter always
  // used 20.0m regardless of actual signal quality.
  //
  // Now:
  //   1. If gpsAccuracyM was set from the backend (from 'accuracy'/'hdop' field),
  //      return it directly.
  //   2. Otherwise derive a reasonable estimate from satellite count, which
  //      correlates well with HDOP on the ST-901/Wanway chipset:
  //        9+ sats → 5m (excellent)
  //        7-8 sats → 8m (good)
  //        5-6 sats → 15m (fair)
  //        <5 sats  → 25m (poor)
  //   3. If no satellite data either, return null so the caller uses its own
  //      fallback (20.0m) — same as before, but now only triggered when we
  //      genuinely have no data.
  double? get gpsAccuracy {
    if (gpsAccuracyM != null && gpsAccuracyM! > 0) return gpsAccuracyM;
    final sats = satellites;
    if (sats == null || sats <= 0) return null;
    if (sats >= 9) return 5.0;
    if (sats >= 7) return 8.0;
    if (sats >= 5) return 15.0;
    return 25.0;
  }

  // ── FIX-21: GPS time getters — return lastGpsTime, not null ──────────────
  //
  // live_tracking_screen._extractGpsFixTime() tries each of these fields in a
  // try/catch and takes the first non-null DateTime. When all returned null,
  // the function returned null and the app used DateTime.now() as the "GPS fix
  // time". These getters now return the actual lastGpsTime stored in the model.

  DateTime? get gpsTime       => lastGpsTime;
  DateTime? get gpsFixTime    => lastGpsTime;
  DateTime? get fixTime       => lastGpsTime;
  DateTime? get lastGpsUpdate => lastGpsTime;
  DateTime? get lastFixTime   => lastGpsTime;

  String? get gpsTimeStr  => lastGpsTime?.toIso8601String();
  String? get rawGpsTime  => lastGpsTime?.toIso8601String();
  String? get deviceTime  => lastGpsTime?.toIso8601String();

  // contactNumber — unused but kept for API compatibility
  String? get contactNumber  => null;

  // ── formattedLocation ─────────────────────────────────────────────────────
  String get formattedLocation {
    if (liveAddress != null && liveAddress!.trim().isNotEmpty) return liveAddress!;
    if (_isValidAddress(formattedLocationStr)) return formattedLocationStr!;
    if (_isValidAddress(location)) return location!;
    if (_isValidAddress(lastKnownLocation?.address)) return lastKnownLocation!.address!;
    if (displayLat != null && displayLng != null) {
      return '${displayLat!.toStringAsFixed(5)}, ${displayLng!.toStringAsFixed(5)}';
    }
    return 'Unknown location';
  }

  static bool _isValidAddress(String? addr) {
    if (addr == null || addr.trim().isEmpty) return false;
    if (addr.trim().length < 12) return false;
    final a = addr.toLowerCase();
    return !(a.contains('village') || a.contains('unknown') ||
             a.contains('near')    || a.contains('unnamed') ||
             a == 'n/a'            || a == 'null');
  }

  // ── Colours / icons ───────────────────────────────────────────────────────

  Color get vehicleColor {
    switch (type) {
      case VehicleType.car:       return const Color(0xff3b82f6);
      case VehicleType.truck:     return const Color(0xfff59e0b);
      case VehicleType.bike:      return const Color(0xff10b981);
      case VehicleType.auto:      return const Color(0xffa855f7);
      case VehicleType.bus:       return const Color(0xffef4444);
      case VehicleType.van:       return const Color(0xff06b6d4);
      case VehicleType.ambulance: return const Color(0xffff4d4d);
      case VehicleType.tractor:   return const Color(0xff84cc16);
      case VehicleType.unknown:
      default:                    return const Color(0xff3b82f6);
    }
  }

  Color get statusColor {
    if (!isOnline) return Colors.grey;
    switch (status) {
      case VehicleStatus.moving:  return Colors.green;
      case VehicleStatus.idle:    return Colors.orange;
      case VehicleStatus.parked:  return Colors.blue;
      case VehicleStatus.towing:  return Colors.deepOrange;
      default:                    return Colors.grey;
    }
  }

  IconData get vehicleIcon {
    switch (type) {
      case VehicleType.car:       return Icons.directions_car;
      case VehicleType.truck:     return Icons.local_shipping;
      case VehicleType.bike:      return Icons.two_wheeler;
      case VehicleType.bus:       return Icons.directions_bus;
      case VehicleType.ambulance: return Icons.local_hospital;
      case VehicleType.van:       return Icons.airport_shuttle;
      case VehicleType.auto:      return Icons.electric_rickshaw;
      case VehicleType.tractor:   return Icons.agriculture;
      default:                    return Icons.location_on;
    }
  }

  // ── fromMap ───────────────────────────────────────────────────────────────
  factory VehicleModel.fromMap(Map<String, dynamic> data) {
    final lat   = _toDouble(data['lat']);
    final lng   = _toDouble(data['lng']);
    final speed = _toDouble(data['speed']) ?? 0.0;

    final lklRaw = data['lastKnownLocation'];
    final LastKnownLocation? lkl = (lklRaw is Map<String, dynamic>)
        ? LastKnownLocation.fromMap(lklRaw)
        : null;

    final rawAddr = _str(data, 'formattedLocation')
                 ?? _str(data, 'address')
                 ?? _str(data, 'positionDetail');

    // FIX-20: Parse gpsAccuracy from multiple backend field names.
    double? parsedAccuracy;
    final accRaw = data['accuracy'] ?? data['gpsAccuracy'] ?? data['gps_accuracy'];
    if (accRaw != null) {
      parsedAccuracy = _toDouble(accRaw);
    }
    if (parsedAccuracy == null || parsedAccuracy <= 0) {
      final hdopRaw = data['hdop'] ?? data['HDOP'];
      if (hdopRaw != null) {
        final hdop = _toDouble(hdopRaw);
        if (hdop != null && hdop > 0) parsedAccuracy = hdop * 5.0;
      }
    }

    return VehicleModel(
      id:         _str(data, 'id')   ?? _str(data, '_id') ??
                  DateTime.now().millisecondsSinceEpoch.toString(),
      name:       _str(data, 'name') ?? 'Vehicle',
      type:       _parseType(data['type']),
      lat:        lat,
      lng:        lng,
      speed:      speed,
      fuel:       _toDouble(data['fuel'])    ?? 100,
      heading:    _toDouble(data['heading']) ?? 0,
      status:     _parseStatus(data['status'], speed),
      lastUpdate: _parseTime(data['lastUpdate']),
      vehicleReg: _str(data, 'vehicleReg'),
      pocName:    _str(data, 'driverName')  ?? _str(data, 'pocName'),
      pocContact: _str(data, 'driverPhone') ?? _str(data, 'pocContact'),
      batteryLevel:        _toDouble(data['batteryLevel']),
      gpsSignal:           _toBool(data['gps'] ?? data['gpsSignal']) ?? true,
      location:            _str(data, 'location'),
      isLive:              _toBool(data['isLive'])   ?? false,
      isOnline:            _toBool(data['isOnline']) ?? false,
      lastOnlineAt:        _parseTime2(data['lastOnlineAt']),
      offlineDuration:     _str(data, 'offlineDuration'),
      lastKnownLocation:   lkl,
      formattedLocationStr: _isValidAddress(rawAddr) ? rawAddr : null,
      lastGpsTime:    _parseTime2(data['lastGpsTime']),
      batteryVoltage: _toDouble(data['voltage']
                              ?? data['batteryVoltage']
                              ?? lkl?.voltage),
      ignitionOn:     _toBool(data['ignition']
                            ?? data['acc']
                            ?? data['ignitionOn']),
      satellites:     _toInt(data['satellites']
                           ?? data['sats']
                           ?? data['sat']),
      gpsAccuracyM:   parsedAccuracy,
      imei:    _str(data, 'imei'),
      simCard: _str(data, 'simCard') ?? _str(data, 'sim'),
      vin:     _str(data, 'vin'),
      ownerId: _str(data, 'ownerId'), // FIX-22
      liveAddress:       null,   // NEVER from backend
      todayKmValue:      null,   // populated by copyWithAnalytics()
      engineHoursValue:  null,
      idleHoursValue:    null,
      runningHoursValue: null,
      maxSpeedValue:     null,
      avgSpeedValue:     null,
      tripCountValue:    null,
    );
  }

  // ── toMap ─────────────────────────────────────────────────────────────────
  Map<String, dynamic> toMap() => {
    'id':                id,
    'name':              name,
    'type':              type.name,
    'lat':               lat,
    'lng':               lng,
    'speed':             speed,
    'fuel':              fuel,
    'heading':           heading,
    'status':            status.name,
    'lastUpdate':        lastUpdate.toIso8601String(),
    'vehicleReg':        vehicleReg,
    'pocName':           pocName,
    'pocContact':        pocContact,
    'batteryLevel':      batteryLevel,
    'gpsSignal':         gpsSignal,
    'location':          location,
    'isLive':            isLive,
    'isOnline':          isOnline,
    'lastOnlineAt':      lastOnlineAt?.toIso8601String(),
    'offlineDuration':   offlineDuration,
    'lastKnownLocation': lastKnownLocation?.toMap(),
    'formattedLocation': formattedLocationStr,
    'lastGpsTime':       lastGpsTime?.toIso8601String(),
    'batteryVoltage':    batteryVoltage,
    'ignitionOn':        ignitionOn,
    'satellites':        satellites,
    'accuracy':          gpsAccuracyM,
    'imei':              imei,
    'simCard':           simCard,
    'vin':               vin,
    'ownerId':           ownerId,           // FIX-22
    'todayKmValue':      todayKmValue,
    'engineHoursValue':  engineHoursValue,
    'idleHoursValue':    idleHoursValue,
    'runningHoursValue': runningHoursValue,
    'maxSpeedValue':     maxSpeedValue,
    'avgSpeedValue':     avgSpeedValue,
    'tripCountValue':    tripCountValue,
    // liveAddress intentionally excluded — runtime only
  };

  // ── copyWith ──────────────────────────────────────────────────────────────
  VehicleModel copyWith({
    double?            lat,
    double?            lng,
    double?            speed,
    double?            heading,
    VehicleStatus?     status,
    DateTime?          lastUpdate,
    bool?              isLive,
    bool?              isOnline,
    String?            vehicleReg,
    String?            name,
    bool?              gpsSignal,
    String?            location,
    double?            fuel,
    double?            batteryLevel,
    DateTime?          lastOnlineAt,
    String?            offlineDuration,
    LastKnownLocation? lastKnownLocation,
    String?            formattedLocationStr,
    DateTime?          lastGpsTime,
    String?            pocName,
    String?            pocContact,
    double?            batteryVoltage,
    bool?              ignitionOn,
    int?               satellites,
    double?            gpsAccuracyM,
    String?            imei,
    String?            simCard,
    String?            vin,
    String?            ownerId,            // FIX-22
    String?            liveAddress,
  }) =>
      VehicleModel(
        id:                   id,
        name:                 name                  ?? this.name,
        type:                 type,
        lat:                  lat                   ?? this.lat,
        lng:                  lng                   ?? this.lng,
        speed:                speed                 ?? this.speed,
        fuel:                 fuel                  ?? this.fuel,
        heading:              heading               ?? this.heading,
        status:               status                ?? this.status,
        lastUpdate:           lastUpdate            ?? this.lastUpdate,
        vehicleReg:           vehicleReg            ?? this.vehicleReg,
        pocName:              pocName               ?? this.pocName,
        pocContact:           pocContact            ?? this.pocContact,
        batteryLevel:         batteryLevel          ?? this.batteryLevel,
        gpsSignal:            gpsSignal             ?? this.gpsSignal,
        location:             location              ?? this.location,
        isLive:               isLive                ?? this.isLive,
        isOnline:             isOnline              ?? this.isOnline,
        lastOnlineAt:         lastOnlineAt          ?? this.lastOnlineAt,
        offlineDuration:      offlineDuration       ?? this.offlineDuration,
        lastKnownLocation:    lastKnownLocation     ?? this.lastKnownLocation,
        formattedLocationStr: formattedLocationStr  ?? this.formattedLocationStr,
        lastGpsTime:          lastGpsTime           ?? this.lastGpsTime,
        batteryVoltage:       batteryVoltage        ?? this.batteryVoltage,
        ignitionOn:           ignitionOn            ?? this.ignitionOn,
        satellites:           satellites            ?? this.satellites,
        gpsAccuracyM:         gpsAccuracyM          ?? this.gpsAccuracyM,
        imei:                 imei                  ?? this.imei,
        simCard:              simCard               ?? this.simCard,
        vin:                  vin                   ?? this.vin,
        ownerId:              ownerId               ?? this.ownerId,  // FIX-22
        liveAddress:          liveAddress           ?? this.liveAddress,
        todayKmValue:      todayKmValue,
        engineHoursValue:  engineHoursValue,
        idleHoursValue:    idleHoursValue,
        runningHoursValue: runningHoursValue,
        maxSpeedValue:     maxSpeedValue,
        avgSpeedValue:     avgSpeedValue,
        tripCountValue:    tripCountValue,
      );

  // ── copyWithAnalytics ─────────────────────────────────────────────────────
  VehicleModel copyWithAnalytics({
    double? todayDistanceKm,
    double? engineHours,
    double? idleHours,
    double? runningHours,
    double? maxSpeed,
    double? avgSpeed,
    int?    tripCount,
  }) =>
      VehicleModel(
        id:                   id,
        name:                 name,
        type:                 type,
        lat:                  lat,
        lng:                  lng,
        speed:                speed,
        fuel:                 fuel,
        heading:              heading,
        status:               status,
        lastUpdate:           lastUpdate,
        vehicleReg:           vehicleReg,
        pocName:              pocName,
        pocContact:           pocContact,
        batteryLevel:         batteryLevel,
        gpsSignal:            gpsSignal,
        location:             location,
        isLive:               isLive,
        isOnline:             isOnline,
        lastOnlineAt:         lastOnlineAt,
        offlineDuration:      offlineDuration,
        lastKnownLocation:    lastKnownLocation,
        formattedLocationStr: formattedLocationStr,
        lastGpsTime:          lastGpsTime,
        batteryVoltage:       batteryVoltage,
        ignitionOn:           ignitionOn,
        satellites:           satellites,
        gpsAccuracyM:         gpsAccuracyM,
        imei:                 imei,
        simCard:              simCard,
        vin:                  vin,
        ownerId:              ownerId,  // FIX-22
        liveAddress:          liveAddress,
        todayKmValue:      todayDistanceKm ?? todayKmValue,
        engineHoursValue:  engineHours     ?? engineHoursValue,
        idleHoursValue:    idleHours       ?? idleHoursValue,
        runningHoursValue: runningHours    ?? runningHoursValue,
        maxSpeedValue:     maxSpeed        ?? maxSpeedValue,
        avgSpeedValue:     avgSpeed        ?? avgSpeedValue,
        tripCountValue:    tripCount       ?? tripCountValue,
      );

  // ── Static helpers ────────────────────────────────────────────────────────

  static String? _str(Map<dynamic, dynamic> m, String k) {
    final v = m[k];
    if (v == null) return null;
    final s = v.toString().trim();
    return s.isEmpty ? null : s;
  }

  static double? _toDouble(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }

  static int? _toInt(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString());
  }

  static bool? _toBool(dynamic v) {
    if (v == null) return null;
    if (v is bool) return v;
    final s = v.toString().toLowerCase().trim();
    if (s == '1' || s == 'true'  || s == 'yes' || s == 'on')  return true;
    if (s == '0' || s == 'false' || s == 'no'  || s == 'off') return false;
    return null;
  }

  static DateTime? _parseTime2(dynamic v) {
    try { return v == null ? null : DateTime.parse(v.toString()).toUtc(); }
    catch (_) { return null; }
  }

  static DateTime _parseTime(dynamic v) =>
      _parseTime2(v) ?? DateTime.now().toUtc();

  static VehicleType _parseType(dynamic v) {
    final s = v?.toString().toLowerCase() ?? '';
    if (s.contains('truck'))     return VehicleType.truck;
    if (s.contains('bike') ||
        s.contains('moto'))      return VehicleType.bike;
    if (s.contains('bus'))       return VehicleType.bus;
    if (s.contains('van'))       return VehicleType.van;
    if (s.contains('auto') ||
        s.contains('rick'))      return VehicleType.auto;
    if (s.contains('tractor'))   return VehicleType.tractor;
    if (s.contains('ambulance')) return VehicleType.ambulance;
    return VehicleType.car;
  }

  static VehicleStatus _parseStatus(dynamic v, double speed) {
    final s = v?.toString().toLowerCase() ?? '';
    if (s.contains('offline')) return VehicleStatus.offline;
    if (s.contains('park'))    return VehicleStatus.parked;
    if (s.contains('tow'))     return VehicleStatus.towing;
    if (s.contains('moving') || speed > 5) return VehicleStatus.moving;
    if (s.contains('idle'))    return VehicleStatus.idle;
    return VehicleStatus.idle;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// vehicleTypeColor
// ─────────────────────────────────────────────────────────────────────────────
Color vehicleTypeColor(String typeKey) {
  switch (typeKey.toLowerCase().trim()) {
    case 'truck':     return const Color(0xfff59e0b);
    case 'bike':      return const Color(0xff10b981);
    case 'auto':      return const Color(0xffa855f7);
    case 'bus':       return const Color(0xffef4444);
    case 'van':       return const Color(0xff06b6d4);
    case 'ambulance': return const Color(0xffff4d4d);
    case 'tractor':   return const Color(0xff84cc16);
    case 'car':
    default:          return const Color(0xff3b82f6);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// VehicleImageWidget
// ─────────────────────────────────────────────────────────────────────────────
class VehicleImageWidget extends StatelessWidget {
  final String type;
  final Color  color;
  final double size;
  final bool   showGlow;

  const VehicleImageWidget({
    super.key,
    required this.type,
    required this.color,
    required this.size,
    this.showGlow = false,
  });

  static IconData _iconFor(String type) {
    switch (type.toLowerCase()) {
      case 'truck':     return Icons.local_shipping_rounded;
      case 'bike':      return Icons.two_wheeler_rounded;
      case 'auto':      return Icons.electric_rickshaw_rounded;
      case 'bus':       return Icons.directions_bus_rounded;
      case 'van':       return Icons.airport_shuttle_rounded;
      case 'ambulance': return Icons.local_hospital_rounded;
      case 'tractor':   return Icons.agriculture_rounded;
      default:          return Icons.directions_car_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final icon = _iconFor(type);
    if (!showGlow) return Icon(icon, color: color, size: size);
    return Stack(alignment: Alignment.center, children: [
      Container(
        width:  size * 1.6,
        height: size * 1.6,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: color.withOpacity(0.35), blurRadius: size * 0.5)]),
      ),
      Icon(icon, color: color, size: size),
    ]);
  }
}