// lib/models/vehicle_model.dart
//
// ✅ NO Firestore dependency — works with REST + Socket.IO backend
// ✅ toMap() sends fields backend expects: latitude/longitude, vehicleReg, etc.
// ✅ fromMap() handles all aliases: lat/latitude, lng/longitude, _id/id, etc.
// ✅ Supports all 8 vehicle types from kVehicleTypes
// ✅ pocName / pocContact for driver info (stored as meta on backend)

import 'package:flutter/material.dart';

class VehicleModel {
  final String  id;
  final String  name;
  final String  type; // 'car','truck','bike','auto','bus','van','ambulance','tractor'

  // ── Primary identifiers ────────────────────────────────────────────────────
  final String?  vehicleReg;   // Registration number / IMEI key on backend
  final String?  pocName;      // Driver / POC name
  final String?  pocContact;   // Driver / POC contact

  // ── GPS / Telemetry ────────────────────────────────────────────────────────
  final double   lat;
  final double   lng;
  final double   speed;
  final double   fuel;
  final double   heading;
  final String   status;       // moving | idle | offline | towing | parked
  final DateTime lastUpdate;
  final double?  batteryLevel;
  final bool?    gpsSignal;
  final String?  location;
  final bool     isLive;

  VehicleModel({
    required this.id,
    required this.type,
    required this.lat,
    required this.lng,
    required this.speed,
    required this.fuel,
    required this.heading,
    required this.status,
    required this.lastUpdate,
    this.vehicleReg,
    this.pocName,
    this.pocContact,
    this.batteryLevel,
    this.gpsSignal,
    this.location,
    this.isLive = false,
    String? name,
  }) : name = name ?? vehicleReg ?? id;

  // ─────────────────────────────────────────────────────────────────────────
  // FROM MAP / JSON  (universal — handles backend + socket payloads)
  // ─────────────────────────────────────────────────────────────────────────
  factory VehicleModel.fromMap(Map<String, dynamic> data, {String? id}) {
    final vehicleId = id ??
        data['id']?.toString() ??
        data['_id']?.toString() ??
        data['imei']?.toString() ??
        data['deviceId']?.toString() ??
        'vehicle_${DateTime.now().millisecondsSinceEpoch}';

    final regNum = data['vehicleReg']?.toString() ??
        data['vehicleNumber']?.toString() ??
        data['number']?.toString() ??
        data['plate']?.toString();

    // lat/lng — accepts both naming conventions
    final lat = (data['lat'] ??
            data['latitude'] ??
            data['last_lat'] ??
            27.1767)
        .toDouble();
    final lng = (data['lng'] ??
            data['lng'] ??
            data['long'] ??
            data['longitude'] ??
            data['last_lng'] ??
            78.0081)
        .toDouble();

    return VehicleModel(
      id:           vehicleId,
      name:         data['name']?.toString() ??
                    data['vehicleName']?.toString() ??
                    regNum ??
                    'Device $vehicleId',
      type:         _parseVehicleType(
                        data['type'] ?? data['vehicleType'] ?? 'car'),
      lat:          lat,
      lng:          lng,
      speed:        (data['speed'] ?? data['speedKmh'] ?? 0.0).toDouble(),
      fuel:         (data['fuel'] ?? data['fuelLevel'] ?? 100.0)
                        .toDouble()
                        .clamp(0.0, 100.0),
      heading:      (data['heading'] ?? data['direction'] ??
                        data['bearing'] ?? data['course'] ?? 0.0).toDouble(),
      status:       _parseStatus(data),
      lastUpdate:   _parseDateTime(
                        data['lastUpdate'] ?? data['last_updated'] ??
                        data['timestamp']),
      vehicleReg:   regNum,
      pocName:      data['pocName']?.toString() ??
                    data['driverName']?.toString() ??
                    data['driver']?.toString(),
      pocContact:   data['pocContact']?.toString() ??
                    data['driverContact']?.toString() ??
                    data['driverPhone']?.toString(),
      batteryLevel: (data['batteryLevel'] ?? data['battery'] ?? data['power'])
                        ?.toDouble(),
      gpsSignal:    data['gpsSignal'] as bool? ??
                    (data['gps'] == true) ??
                    (lat != 0 && lng != 0),
      location:     data['location']?.toString() ??
                    data['address']?.toString(),
      isLive:       data['isLive'] as bool? ?? false,
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // TO MAP  (sent to backend REST API)
  // ─────────────────────────────────────────────────────────────────────────
  // Backend Vehicle model expects:
  //   name, vehicleReg, type, latitude, longitude, speed, fuel,
  //   batteryLevel, heading, status, gpsSignal, isLive
  // Extra fields (pocName, pocContact) are passed through and stored.
  Map<String, dynamic> toMap() {
    return {
      'id':           id,
      'name':         name,
      'vehicleReg':   vehicleReg ?? name,
      'type':         type,
      'latitude':     lat,
      'longitude':    lng,
      'speed':        speed,
      'fuel':         fuel,
      'batteryLevel': batteryLevel ?? 100,
      'heading':      heading,
      'status':       status,
      'gpsSignal':    gpsSignal ?? false,
      'isLive':       isLive,
      'lastUpdate':   lastUpdate.toIso8601String(),
      // Driver fields
      'pocName':      pocName,
      'pocContact':   pocContact,
      'location':     location,
    };
  }

  // ─────────────────────────────────────────────────────────────────────────
  // COPY WITH
  // ─────────────────────────────────────────────────────────────────────────
  VehicleModel copyWith({
    String? id, String? name, String? type,
    double? lat, double? lng, double? speed, double? fuel, double? heading,
    String? status, DateTime? lastUpdate,
    String? vehicleReg, String? pocName, String? pocContact,
    double? batteryLevel, bool? gpsSignal, String? location, bool? isLive,
  }) {
    return VehicleModel(
      id:           id          ?? this.id,
      name:         name        ?? this.name,
      type:         type        ?? this.type,
      lat:          lat         ?? this.lat,
      lng:          lng         ?? this.lng,
      speed:        speed       ?? this.speed,
      fuel:         fuel        ?? this.fuel,
      heading:      heading     ?? this.heading,
      status:       status      ?? this.status,
      lastUpdate:   lastUpdate  ?? this.lastUpdate,
      vehicleReg:   vehicleReg  ?? this.vehicleReg,
      pocName:      pocName     ?? this.pocName,
      pocContact:   pocContact  ?? this.pocContact,
      batteryLevel: batteryLevel ?? this.batteryLevel,
      gpsSignal:    gpsSignal   ?? this.gpsSignal,
      location:     location    ?? this.location,
      isLive:       isLive      ?? this.isLive,
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // UI UTILITIES
  // ─────────────────────────────────────────────────────────────────────────

  String get displayName    => vehicleReg ?? name;
  String get displayDriver  => pocName ?? 'No Driver Assigned';
  String get displayContact => pocContact ?? '';

  String get displayStatus {
    switch (status.toLowerCase()) {
      case 'moving':
      case 'running': return 'Moving';
      case 'idle':
      case 'stopped': return 'Idle';
      case 'parked':  return 'Parked';
      case 'offline': return 'Offline';
      case 'towing':  return 'Towing';
      default:        return status.capitalize();
    }
  }

  Color get statusColor {
    if (!isOnline) return Colors.grey;
    switch (status.toLowerCase()) {
      case 'moving':
      case 'running': return const Color(0xff10b981);
      case 'idle':    return Colors.orangeAccent;
      case 'parked':  return Colors.blueAccent;
      case 'towing':  return Colors.orange;
      default:        return Colors.white24;
    }
  }

  IconData get vehicleIcon {
    switch (type.toLowerCase()) {
      case 'car':       return Icons.directions_car_rounded;
      case 'truck':     return Icons.local_shipping_rounded;
      case 'bike':      return Icons.two_wheeler_rounded;
      case 'auto':      return Icons.electric_rickshaw_rounded;
      case 'bus':       return Icons.directions_bus_rounded;
      case 'van':       return Icons.airport_shuttle_rounded;
      case 'ambulance': return Icons.emergency_rounded;
      case 'tractor':   return Icons.agriculture_rounded;
      default:          return Icons.directions_car_rounded;
    }
  }

  Color get vehicleColor {
    switch (type.toLowerCase()) {
      case 'car':       return const Color(0xff3b82f6);
      case 'truck':     return const Color(0xfff59e0b);
      case 'bike':      return const Color(0xff10b981);
      case 'auto':      return const Color(0xffa855f7);
      case 'bus':       return const Color(0xffef4444);
      case 'van':       return const Color(0xff06b6d4);
      case 'ambulance': return const Color(0xffff4d4d);
      case 'tractor':   return const Color(0xff84cc16);
      default:          return const Color(0xff3b82f6);
    }
  }

  String get vehicleTypeLabel {
    switch (type.toLowerCase()) {
      case 'car':       return 'Car';
      case 'truck':     return 'Truck';
      case 'bike':      return 'Bike';
      case 'auto':      return 'Auto';
      case 'bus':       return 'Bus';
      case 'van':       return 'Van';
      case 'ambulance': return 'Ambulance';
      case 'tractor':   return 'Tractor';
      default:          return type.capitalize();
    }
  }

  /// True if device sent data within last 5 minutes
  bool get isOnline => DateTime.now().difference(lastUpdate).inMinutes < 5;

  // ─────────────────────────────────────────────────────────────────────────
  // PRIVATE HELPERS
  // ─────────────────────────────────────────────────────────────────────────

  static String _parseVehicleType(dynamic t) {
    final s = t.toString().toLowerCase();
    if (s.contains('bike') || s.contains('two') || s.contains('motor'))
      return 'bike';
    if (s.contains('truck') || s.contains('lorry') || s.contains('heavy'))
      return 'truck';
    if (s.contains('bus') || s.contains('coach'))   return 'bus';
    if (s.contains('van') || s.contains('tempo'))   return 'van';
    if (s.contains('ambu'))                         return 'ambulance';
    if (s.contains('tractor') || s.contains('agri'))return 'tractor';
    if (s.contains('auto') || s.contains('rickshaw'))return 'auto';
    return 'car';
  }

  static String _parseStatus(Map<String, dynamic> data) {
    if (data['status'] != null) {
      final s = data['status'].toString().toLowerCase();
      if (s.contains('mov') || s.contains('run')) return 'moving';
      if (s.contains('park'))                      return 'parked';
      if (s.contains('idle') || s.contains('stop')) return 'idle';
      if (s.contains('off'))                       return 'offline';
      if (s.contains('tow'))                       return 'towing';
    }
    final spd = (data['speed'] ?? 0.0).toDouble();
    if (spd > 2) return 'moving';
    return 'idle';
  }

  static DateTime _parseDateTime(dynamic value) {
    if (value == null) return DateTime.now();
    try {
      if (value is DateTime) return value;
      if (value is String)   return DateTime.tryParse(value) ?? DateTime.now();
      if (value is int)
        return DateTime.fromMillisecondsSinceEpoch(value);
    } catch (_) {}
    return DateTime.now();
  }
}

extension StringExtension on String {
  String capitalize() {
    if (isEmpty) return this;
    return '${this[0].toUpperCase()}${substring(1).toLowerCase()}';
  }
}