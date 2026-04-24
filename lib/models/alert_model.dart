// lib/models/alert_model.dart
import 'package:flutter/material.dart';

enum AlertPriority { critical, high, medium, low }

enum AlertType {
  // Speed
  overspeed,
  extremeOverspeed,
  // Driving behaviour
  harshBraking,
  harshAcceleration,
  // Geofence
  geofenceExit,
  geofenceEnter,
  // Engine / power
  ignitionOn,
  ignitionOff,
  powerCut,
  // Vehicle state
  idling,
  parking,
  unauthorizedMovement,
  // Device health
  lowFuel,
  lowBattery,
  gpsLost,
  // Maintenance
  engineOverheat,
  maintenanceDue,
}

@immutable
class AlertTheme {
  final Color    primary;
  final IconData icon;
  final String   categoryLabel;
  const AlertTheme._({
    required this.primary,
    required this.icon,
    required this.categoryLabel,
  });

  static AlertTheme of(AlertType type) {
    switch (type) {
      case AlertType.overspeed:
        return const AlertTheme._(
          primary: Color(0xffef4444),
          icon: Icons.speed,
          categoryLabel: 'Speed',
        );
      case AlertType.extremeOverspeed:
        return const AlertTheme._(
          primary: Color(0xffdc2626),
          icon: Icons.speed,
          categoryLabel: 'Speed',
        );
      case AlertType.harshBraking:
        return const AlertTheme._(
          primary: Color(0xffef4444),
          icon: Icons.warning_amber_rounded,
          categoryLabel: 'Driving',
        );
      case AlertType.harshAcceleration:
        return const AlertTheme._(
          primary: Color(0xfff97316),
          icon: Icons.arrow_upward_rounded,
          categoryLabel: 'Driving',
        );
      case AlertType.geofenceExit:
        return const AlertTheme._(
          primary: Color(0xfff59e0b),
          icon: Icons.location_off_rounded,
          categoryLabel: 'Geofence',
        );
      case AlertType.geofenceEnter:
        return const AlertTheme._(
          primary: Color(0xff10b981),
          icon: Icons.location_on_rounded,
          categoryLabel: 'Geofence',
        );
      case AlertType.ignitionOn:
        return const AlertTheme._(
          primary: Color(0xff10b981),
          icon: Icons.power_rounded,
          categoryLabel: 'Ignition',
        );
      case AlertType.ignitionOff:
        return const AlertTheme._(
          primary: Color(0xff6b7280),
          icon: Icons.power_off_rounded,
          categoryLabel: 'Ignition',
        );
      case AlertType.powerCut:
        return const AlertTheme._(
          primary: Color(0xffef4444),
          icon: Icons.flash_off_rounded,
          categoryLabel: 'Power',
        );
      case AlertType.idling:
        return const AlertTheme._(
          primary: Color(0xfffbbf24),
          icon: Icons.pause_circle_outline_rounded,
          categoryLabel: 'Engine',
        );
      case AlertType.parking:
        return const AlertTheme._(
          primary: Color(0xff3b82f6),
          icon: Icons.local_parking_rounded,
          categoryLabel: 'Parking',
        );
      case AlertType.unauthorizedMovement:
        return const AlertTheme._(
          primary: Color(0xffef4444),
          icon: Icons.security_rounded,
          categoryLabel: 'Security',
        );
      case AlertType.lowFuel:
        return const AlertTheme._(
          primary: Color(0xfff97316),
          icon: Icons.local_gas_station_rounded,
          categoryLabel: 'Fuel',
        );
      case AlertType.lowBattery:
        return const AlertTheme._(
          primary: Color(0xff3b82f6),
          icon: Icons.battery_alert_rounded,
          categoryLabel: 'Battery',
        );
      case AlertType.gpsLost:
        return const AlertTheme._(
          primary: Color(0xff8b5cf6),
          icon: Icons.gps_off_rounded,
          categoryLabel: 'GPS',
        );
      case AlertType.engineOverheat:
        return const AlertTheme._(
          primary: Color(0xffef4444),
          icon: Icons.thermostat_rounded,
          categoryLabel: 'Engine',
        );
      case AlertType.maintenanceDue:
        return const AlertTheme._(
          primary: Color(0xff6b7280),
          icon: Icons.build_rounded,
          categoryLabel: 'Maintenance',
        );
    }
  }
}

@immutable
class AlertModel {
  final String        id;
  final String        vehicleId;
  final String        vehicleReg;
  final String        vehicleName;
  final String        title;
  final String        message;
  final AlertType     type;
  final AlertPriority priority;
  final DateTime      timestamp;
  final double?       latitude;
  final double?       longitude;
  final double?       speed;
  final String?       pocName;
  final String?       pocContact;
  final String?       vehicleType;
  final bool          isRead;
  final bool          isAcknowledged;

  const AlertModel({
    required this.id,
    required this.vehicleId,
    required this.vehicleReg,
    required this.title,
    required this.message,
    required this.type,
    required this.priority,
    required this.timestamp,
    this.vehicleName    = '',
    this.latitude,
    this.longitude,
    this.speed,
    this.pocName,
    this.pocContact,
    this.vehicleType,
    this.isRead         = false,
    this.isAcknowledged = false,
  });

  // ── Computed getters ────────────────────────────────────────────────────────
  AlertTheme get theme         => AlertTheme.of(type);
  bool       get isUrgent      => priority == AlertPriority.critical;
  String     get priorityLabel => priority.name.toUpperCase();

  Color get priorityColor {
    switch (priority) {
      case AlertPriority.critical: return const Color(0xffef4444);
      case AlertPriority.high:     return const Color(0xfff97316);
      case AlertPriority.medium:   return const Color(0xfffbbf24);
      case AlertPriority.low:      return const Color(0xff10b981);
    }
  }

  String get timeAgo {
    final d = DateTime.now().difference(timestamp);
    if (d.inSeconds < 60) return '${d.inSeconds}s ago';
    if (d.inMinutes < 60) return '${d.inMinutes}m ago';
    if (d.inHours   < 24) return '${d.inHours}h ago';
    return '${d.inDays}d ago';
  }

  String get displayVehicle => vehicleName.isNotEmpty ? vehicleName : vehicleReg;

  bool get hasLocation => latitude != null && longitude != null;

  // ── fromJson ────────────────────────────────────────────────────────────────
  factory AlertModel.fromJson(Map<String, dynamic> j) => AlertModel(
    id:             _s(j['id']   ?? j['_id'])   ?? '',
    vehicleId:      _s(j['vehicleId'] ?? j['vehicle']) ?? '',
    vehicleReg:     _s(j['vehicleReg'])          ?? 'N/A',
    vehicleName:    _s(j['vehicleName'])          ?? '',
    title:          _s(j['title'])                ?? '',
    message:        _s(j['message'])              ?? '',
    type:           _parseType(j['type']),
    priority:       _parsePriority(j['priority'] ?? j['severity']),
    timestamp:      _parseTime(j['timestamp'] ?? j['createdAt']),
    latitude:       _d(j['latitude']  ?? j['lat']),
    longitude:      _d(j['longitude'] ?? j['lng']),
    speed:          _d(j['speed']),
    pocName:        _s(j['pocName']),
    pocContact:     _s(j['pocContact']),
    vehicleType:    _s(j['vehicleType']),
    isRead:         j['isRead']         == true,
    isAcknowledged: j['isAcknowledged'] == true,
  );

  // ── toJson ──────────────────────────────────────────────────────────────────
  Map<String, dynamic> toJson() => {
    'id':             id,
    'vehicleId':      vehicleId,
    'vehicleReg':     vehicleReg,
    'vehicleName':    vehicleName,
    'title':          title,
    'message':        message,
    'type':           type.name,
    'priority':       priority.name,
    'timestamp':      timestamp.toIso8601String(),
    'latitude':       latitude,
    'longitude':      longitude,
    'speed':          speed,
    'pocName':        pocName,
    'pocContact':     pocContact,
    'vehicleType':    vehicleType,
    'isRead':         isRead,
    'isAcknowledged': isAcknowledged,
  };

  // ── copyWith ────────────────────────────────────────────────────────────────
  AlertModel copyWith({bool? isRead, bool? isAcknowledged}) => AlertModel(
    id:             id,
    vehicleId:      vehicleId,
    vehicleReg:     vehicleReg,
    vehicleName:    vehicleName,
    title:          title,
    message:        message,
    type:           type,
    priority:       priority,
    timestamp:      timestamp,
    latitude:       latitude,
    longitude:      longitude,
    speed:          speed,
    pocName:        pocName,
    pocContact:     pocContact,
    vehicleType:    vehicleType,
    isRead:         isRead         ?? this.isRead,
    isAcknowledged: isAcknowledged ?? this.isAcknowledged,
  );

  // ── Parsers ─────────────────────────────────────────────────────────────────
  static String? _s(dynamic v) {
    if (v == null) return null;
    final s = v.toString().trim();
    return s.isEmpty ? null : s;
  }

  static double? _d(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }

  static DateTime _parseTime(dynamic v) {
    try {
      if (v == null) return DateTime.now();
      return DateTime.parse(v.toString());
    } catch (_) {
      return DateTime.now();
    }
  }

  static AlertType _parseType(dynamic v) {
    final s = v?.toString().toLowerCase().trim() ?? '';
    // Exact enum name match first
    for (final t in AlertType.values) {
      if (t.name.toLowerCase() == s) return t;
    }
    // Fuzzy match for backend string variants
    if (s.contains('extreme') || s.contains('120')) return AlertType.extremeOverspeed;
    if (s.contains('speed'))        return AlertType.overspeed;
    if (s.contains('harsh') && s.contains('brak')) return AlertType.harshBraking;
    if (s.contains('harsh') && s.contains('acc'))  return AlertType.harshAcceleration;
    if (s.contains('harsh'))        return AlertType.harshBraking;
    if (s.contains('exit'))         return AlertType.geofenceExit;
    if (s.contains('enter'))        return AlertType.geofenceEnter;
    if (s.contains('geofence'))     return AlertType.geofenceExit;
    if (s.contains('park'))         return AlertType.parking;
    if (s.contains('idle') || s.contains('idling')) return AlertType.idling;
    if (s.contains('fuel'))         return AlertType.lowFuel;
    if (s.contains('battery'))      return AlertType.lowBattery;
    if (s.contains('gps'))          return AlertType.gpsLost;
    if (s.contains('power') || s.contains('cut'))  return AlertType.powerCut;
    if (s.contains('ignition') && s.contains('on'))  return AlertType.ignitionOn;
    if (s.contains('ignition') && s.contains('off')) return AlertType.ignitionOff;
    if (s.contains('unauthorized') || s.contains('movement')) return AlertType.unauthorizedMovement;
    if (s.contains('heat'))         return AlertType.engineOverheat;
    if (s.contains('maintenance'))  return AlertType.maintenanceDue;
    return AlertType.idling;
  }

  static AlertPriority _parsePriority(dynamic v) {
    final s = v?.toString().toLowerCase() ?? '';
    if (s.contains('crit'))   return AlertPriority.critical;
    if (s.contains('high'))   return AlertPriority.high;
    if (s.contains('med'))    return AlertPriority.medium;
    return AlertPriority.low;
  }
}