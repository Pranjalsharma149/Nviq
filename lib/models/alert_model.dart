// lib/models/alert_model.dart
//
// Unified AlertModel — merges all 3 versions you had.
// ✅ AlertType includes 'idle' and 'parking' from v3
// ✅ fromJson handles backend field names (_id → id, etc.)
// ✅ vehicleReg as primary display ID
// ✅ copyWith preserves existing isAcknowledged

import 'package:flutter/material.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ENUMS
// ─────────────────────────────────────────────────────────────────────────────

enum AlertPriority { critical, high, medium, low }

enum AlertType {
  overspeed,
  powerCut,
  geofenceExit,
  geofenceEnter,
  unauthorizedMovement,
  ignitionOn,
  ignitionOff,
  harshBraking,
  harshAcceleration,
  lowFuel,
  lowBattery,
  gpsLost,
  idle,
  parking,
  engineOverheat,
  maintenanceDue,
}

// ─────────────────────────────────────────────────────────────────────────────
// ALERT THEME
// ─────────────────────────────────────────────────────────────────────────────

class AlertTheme {
  final Color    primary;
  final IconData icon;
  final String   soundFile;    // '' = no sound yet
  final String   categoryLabel;

  const AlertTheme({
    required this.primary,
    required this.icon,
    required this.soundFile,
    required this.categoryLabel,
  });

  static AlertTheme of(AlertType type) {
    switch (type) {
      case AlertType.overspeed:
        return const AlertTheme(
          primary:       Color(0xffef4444),
          icon:          Icons.speed_rounded,
          soundFile:     '',
          categoryLabel: 'Speed',
        );
      case AlertType.powerCut:
        return const AlertTheme(
          primary:       Color(0xffef4444),
          icon:          Icons.power_off_rounded,
          soundFile:     '',
          categoryLabel: 'Power',
        );
      case AlertType.geofenceExit:
        return const AlertTheme(
          primary:       Color(0xfff59e0b),
          icon:          Icons.location_off_rounded,
          soundFile:     'geofence.mpeg',
          categoryLabel: 'Geofence',
        );
      case AlertType.geofenceEnter:
        return const AlertTheme(
          primary:       Color(0xff10b981),
          icon:          Icons.location_on_rounded,
          soundFile:     'geofence.mpeg',
          categoryLabel: 'Geofence',
        );
      case AlertType.unauthorizedMovement:
        return const AlertTheme(
          primary:       Color(0xfff97316),
          icon:          Icons.security_rounded,
          soundFile:     '',
          categoryLabel: 'Security',
        );
      case AlertType.ignitionOn:
        return const AlertTheme(
          primary:       Color(0xff3b82f6),
          icon:          Icons.flash_on_rounded,
          soundFile:     'ignition on.mpeg',
          categoryLabel: 'Ignition',
        );
      case AlertType.ignitionOff:
        return const AlertTheme(
          primary:       Color(0xff94a3b8),
          icon:          Icons.power_settings_new_rounded,
          soundFile:     'ignition off.mpeg',
          categoryLabel: 'Ignition',
        );
      case AlertType.harshBraking:
        return const AlertTheme(
          primary:       Color(0xffa855f7),
          icon:          Icons.crisis_alert_rounded,
          soundFile:     '',
          categoryLabel: 'Driving',
        );
      case AlertType.harshAcceleration:
        return const AlertTheme(
          primary:       Color(0xffe879f9),
          icon:          Icons.arrow_upward_rounded,
          soundFile:     '',
          categoryLabel: 'Driving',
        );
      case AlertType.lowFuel:
        return const AlertTheme(
          primary:       Color(0xfffbbf24),
          icon:          Icons.local_gas_station_rounded,
          soundFile:     '',
          categoryLabel: 'Fuel',
        );
      case AlertType.lowBattery:
        return const AlertTheme(
          primary:       Color(0xfffbbf24),
          icon:          Icons.battery_alert_rounded,
          soundFile:     '',
          categoryLabel: 'Battery',
        );
      case AlertType.gpsLost:
        return const AlertTheme(
          primary:       Color(0xffef4444),
          icon:          Icons.gps_off_rounded,
          soundFile:     '',
          categoryLabel: 'GPS',
        );
      case AlertType.idle:
        return const AlertTheme(
          primary:       Color(0xfff97316),
          icon:          Icons.hourglass_bottom_rounded,
          soundFile:     'idle.mpeg',
          categoryLabel: 'Engine',
        );
      case AlertType.parking:
        return const AlertTheme(
          primary:       Color(0xff6366f1),
          icon:          Icons.local_parking_rounded,
          soundFile:     'parking alert.mpeg',
          categoryLabel: 'Parking',
        );
      case AlertType.engineOverheat:
        return const AlertTheme(
          primary:       Color(0xffff6b35),
          icon:          Icons.thermostat_rounded,
          soundFile:     '',
          categoryLabel: 'Engine',
        );
      case AlertType.maintenanceDue:
        return const AlertTheme(
          primary:       Color(0xff84cc16),
          icon:          Icons.build_rounded,
          soundFile:     '',
          categoryLabel: 'Maintenance',
        );
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// ALERT MODEL
// ─────────────────────────────────────────────────────────────────────────────

class AlertModel {
  final String        id;
  final String        vehicleId;
  final String        vehicleReg;     // primary display identifier
  final String?       vehicleName;    // friendly name (optional)
  final String?       pocName;
  final String?       pocContact;
  final String        vehicleType;
  final String        title;
  final String        message;
  final AlertType     type;
  final AlertPriority priority;
  final DateTime      timestamp;
  final double?       speed;
  final double?       latitude;
  final double?       longitude;
  bool isAcknowledged;
  bool isRead;

  AlertModel({
    required this.id,
    required this.vehicleId,
    required this.vehicleReg,
    this.vehicleName,
    this.pocName,
    this.pocContact,
    this.vehicleType = 'car',
    required this.title,
    required this.message,
    required this.type,
    required this.priority,
    required this.timestamp,
    this.speed,
    this.latitude,
    this.longitude,
    this.isAcknowledged = false,
    this.isRead         = false,
  });

  AlertTheme get theme => AlertTheme.of(type);

  String get priorityLabel {
    switch (priority) {
      case AlertPriority.critical: return 'CRITICAL';
      case AlertPriority.high:     return 'HIGH';
      case AlertPriority.medium:   return 'MEDIUM';
      case AlertPriority.low:      return 'LOW';
    }
  }

  Color get priorityColor {
    switch (priority) {
      case AlertPriority.critical: return const Color(0xffef4444);
      case AlertPriority.high:     return const Color(0xfff97316);
      case AlertPriority.medium:   return const Color(0xff3b82f6);
      case AlertPriority.low:      return const Color(0xff94a3b8);
    }
  }

  bool get isUrgent =>
      priority == AlertPriority.critical || priority == AlertPriority.high;

  // ── FROM JSON (backend response) ──────────────────────────────────────────
  factory AlertModel.fromJson(Map<String, dynamic> j) {
    try {
      return AlertModel(
        id: j['id']?.toString() ??
            j['_id']?.toString() ??
            'alert_${DateTime.now().millisecondsSinceEpoch}',
        vehicleId:   j['vehicleId']?.toString() ?? '',
        vehicleReg:  j['vehicleReg']?.toString() ??
                     j['vehicleNumber']?.toString() ?? 'N/A',
        vehicleName: j['vehicleName']?.toString() ?? j['name']?.toString(),
        pocName:     j['pocName']?.toString() ??
                     j['driverName']?.toString(),
        pocContact:  j['pocContact']?.toString() ??
                     j['driverPhone']?.toString(),
        vehicleType: j['vehicleType']?.toString() ?? 'car',
        title:       j['title']   ?? 'Alert',
        message:     j['message'] ?? '',
        type:        _parseType(j['type']),
        priority:    _parsePriority(j['priority']),
        timestamp:   _parseTs(
            j['timestamp'] ?? j['time'] ?? j['createdAt']),
        speed:       (j['speed'] as num?)?.toDouble(),
        latitude:    (j['latitude']  ?? j['lat'])  as double?,
        longitude:   (j['longitude'] ?? j['lng']) as double?,
        isAcknowledged: j['isAcknowledged'] ?? false,
        isRead:         j['isRead']          ?? false,
      );
    } catch (e) {
      debugPrint('AlertModel.fromJson error: $e');
      return AlertModel(
        id:         'err_${DateTime.now().millisecondsSinceEpoch}',
        vehicleId:  '',
        vehicleReg: 'N/A',
        title:      'Parse Error',
        message:    'Failed to parse alert',
        type:       AlertType.lowFuel,
        priority:   AlertPriority.low,
        timestamp:  DateTime.now(),
      );
    }
  }

  factory AlertModel.fromMap(Map<String, dynamic> map) =>
      AlertModel.fromJson(map);

  Map<String, dynamic> toJson() => {
        'id':            id,
        'vehicleId':     vehicleId,
        'vehicleReg':    vehicleReg,
        'vehicleName':   vehicleName,
        'pocName':       pocName,
        'pocContact':    pocContact,
        'vehicleType':   vehicleType,
        'title':         title,
        'message':       message,
        'type':          type.name,
        'priority':      priority.name,
        'timestamp':     timestamp.toIso8601String(),
        'speed':         speed,
        'latitude':      latitude,
        'longitude':     longitude,
        'isAcknowledged': isAcknowledged,
        'isRead':         isRead,
      };

  /// copyWith — preserves isAcknowledged unless explicitly passed
  AlertModel copyWith({bool? isRead, bool? isAcknowledged}) {
    return AlertModel(
      id:             id,
      vehicleId:      vehicleId,
      vehicleReg:     vehicleReg,
      vehicleName:    vehicleName,
      pocName:        pocName,
      pocContact:     pocContact,
      vehicleType:    vehicleType,
      title:          title,
      message:        message,
      type:           type,
      priority:       priority,
      timestamp:      timestamp,
      speed:          speed,
      latitude:       latitude,
      longitude:      longitude,
      isRead:         isRead          ?? this.isRead,
      isAcknowledged: isAcknowledged  ?? this.isAcknowledged,
    );
  }

  // ── PARSERS ───────────────────────────────────────────────────────────────

  static AlertType _parseType(dynamic v) {
    if (v == null) return AlertType.idle;
    final s = v.toString().toLowerCase()
        .replaceAll(' ', '').replaceAll('_', '');
    for (final e in AlertType.values) {
      if (s.contains(e.name.toLowerCase())) return e;
    }
    // Common backend alias mappings
    if (s.contains('speed'))   return AlertType.overspeed;
    if (s.contains('fuel'))    return AlertType.lowFuel;
    if (s.contains('batt'))    return AlertType.lowBattery;
    if (s.contains('gps'))     return AlertType.gpsLost;
    if (s.contains('geo'))     return AlertType.geofenceExit;
    if (s.contains('ignition'))return AlertType.ignitionOn;
    return AlertType.idle;
  }

  static AlertPriority _parsePriority(dynamic v) {
    if (v == null) return AlertPriority.low;
    final s = v.toString().toLowerCase();
    for (final e in AlertPriority.values) {
      if (s.contains(e.name)) return e;
    }
    if (s == 'status') return AlertPriority.low;
    return AlertPriority.low;
  }

  static DateTime _parseTs(dynamic v) {
    try {
      if (v == null)        return DateTime.now();
      if (v is DateTime)    return v;
      if (v is String)      return DateTime.tryParse(v) ?? DateTime.now();
      if (v is int)
        return DateTime.fromMillisecondsSinceEpoch(v);
    } catch (_) {}
    return DateTime.now();
  }
}