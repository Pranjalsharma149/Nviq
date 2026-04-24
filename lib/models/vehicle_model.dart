// lib/models/vehicle_model.dart

import 'package:flutter/material.dart';

class VehicleConfig {
  static const double maxSpeed               = 300.0;
  static const int    onlineThresholdSeconds = 300;
  static const bool   debug = bool.fromEnvironment('VEHICLE_DEBUG', defaultValue: false);
}

enum VehicleStatus { moving, idle, parked, offline, towing, unknown }
enum VehicleType   { car, truck, bike, auto, bus, van, ambulance, tractor, unknown }

// ── Last Known Location ──────────────────────────────────────────────────────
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

// ── VehicleModel ─────────────────────────────────────────────────────────────
@immutable
class VehicleModel {
  final String  id;
  final String  name;
  final VehicleType type;

  final String? vehicleReg;
  final String? pocName;
  final String? pocContact;

  // ✅ These come directly from backend toJSON transform:
  // • Online device  → live GPS coords
  // • Offline device → lastKnownLocation coords
  // • No position    → null
  // Never use raw latitude/longitude from DB — always use these.
  final double? lat;
  final double? lng;

  final double  speed;
  final double  fuel;
  final double  heading;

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

  // These come from backend toJSON:
  final String?   formattedLocationStr;  // 'formattedLocation' field
  final DateTime? lastGpsTime;           // actual GPS timestamp from device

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
    this.gpsSignal           = true,
    this.location,
    this.isLive              = false,
    this.lastOnlineAt,
    this.offlineDuration,
    this.lastKnownLocation,
    this.formattedLocationStr,
    this.lastGpsTime,
  });

  // ── GETTERS ────────────────────────────────────────────────────────────────

  String get displayName   => vehicleReg ?? name;
  String get displayDriver => pocName ?? 'No Driver';
  String get vehicleTypeKey   => type.name;
  String get vehicleTypeLabel => type.name.toUpperCase();

  String get displayContact =>
      (pocContact != null && pocContact!.trim().isNotEmpty)
          ? pocContact!.trim()
          : '';

  // ✅ Use lat/lng directly — backend toJSON already resolved the correct coords.
  // Only fall back to lastKnownLocation if backend somehow sent null.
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

  // Offline label
  String get offlineLabel {
    if (isOnline) return 'Online';
    if (offlineDuration != null) return 'Offline $offlineDuration';
    if (lastOnlineAt != null) {
      final diff = DateTime.now().difference(lastOnlineAt!);
      if (diff.inDays    > 0) return 'Offline ${diff.inDays}d ${diff.inHours.remainder(24)}h';
      if (diff.inHours   > 0) return 'Offline ${diff.inHours}h ${diff.inMinutes.remainder(60)}m';
      if (diff.inMinutes > 0) return 'Offline ${diff.inMinutes}m';
      return 'Offline just now';
    }
    return 'Offline';
  }

  // Voltage from last known location
  String get voltageLabel {
    final v = lastKnownLocation?.voltage;
    return v != null ? '${v.toStringAsFixed(1)}V' : '--';
  }

  // Odometer from last known location
  String get odometerLabel {
    final o = lastKnownLocation?.odometer;
    return o != null ? '${o.toStringAsFixed(0)} KM' : '--';
  }

  // Last GPS time — use backend's lastGpsTime field directly
  String get lastSeenLabel {
    final t = lastGpsTime ?? lastKnownLocation?.timestamp ?? lastOnlineAt;
    if (t == null) return 'Never';
    final diff = DateTime.now().difference(t);
    if (diff.inSeconds < 10)  return 'just now';
    if (diff.inMinutes < 1)   return '${diff.inSeconds}s ago';
    if (diff.inHours   < 1)   return '${diff.inMinutes}m ago';
    if (diff.inDays    < 1)   return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  String get lastUpdateAgo {
    final diff = DateTime.now().difference(lastUpdate);
    if (diff.inSeconds < 10)  return 'just now';
    if (diff.inMinutes < 1)   return '${diff.inSeconds}s ago';
    if (diff.inHours   < 1)   return '${diff.inMinutes}m ago';
    if (diff.inDays    < 1)   return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  // ✅ Use backend's formattedLocation directly — it already resolves
  // live address vs last known address vs 'Location unavailable'
  String get formattedLocation =>
      formattedLocationStr ??
      location             ??
      lastKnownLocation?.address ??
      'Unknown location';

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

  // ── FROM MAP ───────────────────────────────────────────────────────────────
  // ✅ Backend toJSON sends 'lat'/'lng' already resolved to the best coords.
  // We read those directly — no client-side coord resolution needed.
  factory VehicleModel.fromMap(Map<String, dynamic> data) {
    final lat   = _toDouble(data['lat']);
    final lng   = _toDouble(data['lng']);
    final speed = _toDouble(data['speed']) ?? 0.0;

    final lklRaw = data['lastKnownLocation'];
    final LastKnownLocation? lkl = (lklRaw is Map<String, dynamic>)
        ? LastKnownLocation.fromMap(lklRaw)
        : null;

    return VehicleModel(
      id:         _str(data, 'id') ?? _str(data, '_id') ??
                  DateTime.now().millisecondsSinceEpoch.toString(),
      name:       _str(data, 'name')        ?? 'Vehicle',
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
      batteryLevel:      _toDouble(data['battery'] ?? data['batteryLevel']),
      gpsSignal:         _toBool(data['gps'] ?? data['gpsSignal']) ?? true,
      location:          _str(data, 'location'),
      isLive:            _toBool(data['isLive'])   ?? false,
      isOnline:          _toBool(data['isOnline']) ?? false,
      lastOnlineAt:      _parseTime2(data['lastOnlineAt']),
      offlineDuration:   _str(data, 'offlineDuration'),
      lastKnownLocation: lkl,
      // ✅ Read backend-resolved fields directly
      formattedLocationStr: _str(data, 'formattedLocation'),
      lastGpsTime:          _parseTime2(data['lastGpsTime']),
    );
  }

  // ── TO MAP ─────────────────────────────────────────────────────────────────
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
  };

  // ── COPYWITH ───────────────────────────────────────────────────────────────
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
  }) => VehicleModel(
    id:                  id,
    name:                name               ?? this.name,
    type:                type,
    lat:                 lat                ?? this.lat,
    lng:                 lng                ?? this.lng,
    speed:               speed              ?? this.speed,
    fuel:                fuel               ?? this.fuel,
    heading:             heading            ?? this.heading,
    status:              status             ?? this.status,
    lastUpdate:          lastUpdate         ?? this.lastUpdate,
    vehicleReg:          vehicleReg         ?? this.vehicleReg,
    pocName:             pocName,
    pocContact:          pocContact,
    batteryLevel:        batteryLevel       ?? this.batteryLevel,
    gpsSignal:           gpsSignal          ?? this.gpsSignal,
    location:            location           ?? this.location,
    isLive:              isLive             ?? this.isLive,
    isOnline:            isOnline           ?? this.isOnline,
    lastOnlineAt:        lastOnlineAt       ?? this.lastOnlineAt,
    offlineDuration:     offlineDuration    ?? this.offlineDuration,
    lastKnownLocation:   lastKnownLocation  ?? this.lastKnownLocation,
    formattedLocationStr: formattedLocationStr ?? this.formattedLocationStr,
    lastGpsTime:         lastGpsTime        ?? this.lastGpsTime,
  );

  // ── HELPERS ────────────────────────────────────────────────────────────────
  static String? _str(Map m, String k) {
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

  static bool? _toBool(dynamic v) {
    if (v == null) return null;
    if (v is bool) return v;
    return v.toString().toLowerCase() == 'true';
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
    if (s.contains('bike'))      return VehicleType.bike;
    if (s.contains('bus'))       return VehicleType.bus;
    if (s.contains('van'))       return VehicleType.van;
    if (s.contains('auto'))      return VehicleType.auto;
    if (s.contains('tractor'))   return VehicleType.tractor;
    if (s.contains('ambulance')) return VehicleType.ambulance;
    return VehicleType.car;
  }

  static VehicleStatus _parseStatus(dynamic v, double speed) {
    final s = v?.toString().toLowerCase() ?? '';
    if (s.contains('offline')) return VehicleStatus.offline;
    if (s.contains('park'))    return VehicleStatus.parked;
    if (s.contains('tow'))     return VehicleStatus.towing;
    if (s.contains('idle'))    return VehicleStatus.idle;
    if (speed > 5)             return VehicleStatus.moving;
    return VehicleStatus.idle;
  }
}