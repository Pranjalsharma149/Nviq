import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

class VehicleModel {
  final String id;
  final String name;
  final String type; // 'bike', 'truck', 'car', 'auto'
  final double lat;
  final double lng;
  final double speed;
  final double fuel;
  final double heading;
  final String status;
  final DateTime lastUpdate;
  final String? vehicleReg; // Registration number
  final double? batteryLevel; // Device battery %
  final bool? gpsSignal; // GPS status
  final String? driverName; // Assigned driver
  final String? location; // Location description
  final bool isLive;

  VehicleModel({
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
    this.vehicleReg,
    this.batteryLevel,
    this.gpsSignal,
    this.driverName,
    this.location,
    this.isLive = false,
  });

  // --- 1. FROM FIRESTORE DOCUMENT ---
  factory VehicleModel.fromFirestore(DocumentSnapshot doc) {
    final data = (doc.data() as Map<String, dynamic>?) ?? {};
    return VehicleModel.fromMap(data, id: doc.id);
  }

  // --- 2. FROM MAP/JSON (Universal GPS Adapter) ---
  factory VehicleModel.fromMap(Map<String, dynamic> data, {String? id}) {
    // 2G Trackers often use IMEI as the ID
    final vehicleId = id ?? 
                    data['id']?.toString() ?? 
                    data['imei']?.toString() ??
                    data['deviceId']?.toString() ?? 
                    data['vehicleNumber']?.toString() ?? 
                    'UNKNOWN_${DateTime.now().millisecondsSinceEpoch}';
    
    final vehicleNumber = data['vehicleNumber'] ?? data['vehicleReg'] ?? data['number'] ?? data['plate'];
    
    return VehicleModel(
      id: vehicleId,
      name: data['name']?.toString() ?? 
            data['deviceName']?.toString() ?? 
            data['vehicleName']?.toString() ?? 
            'Vehicle ${vehicleNumber ?? "New"}',
      type: _getVehicleType(data['type'] ?? data['vehicleType'] ?? data['deviceType'] ?? 'truck'),
      // Flexible coordinate parsing
      lat: (data['lat'] ?? data['latitude'] ?? data['last_lat'] ?? 27.1767).toDouble(),
      lng: (data['lng'] ?? data['long'] ?? data['longitude'] ?? data['last_lng'] ?? 78.0081).toDouble(),
      speed: (data['speed'] ?? data['speedKmh'] ?? data['velocity'] ?? 0.0).toDouble(),
      fuel: (data['fuel'] ?? data['fuelLevel'] ?? data['battery'] ?? 100.0).toDouble().clamp(0.0, 100.0),
      heading: (data['heading'] ?? data['direction'] ?? data['bearing'] ?? data['course'] ?? 0.0).toDouble(),
      status: _getVehicleStatusFromGPS(data),
      lastUpdate: _parseDateTime(data['lastUpdate'] ?? data['last_updated'] ?? data['timestamp'] ?? data['serverTime']),
      vehicleReg: vehicleNumber?.toString(),
      batteryLevel: (data['battery'] ?? data['batteryLevel'] ?? data['power'])?.toDouble(),
      gpsSignal: data['gps'] == true || data['gpsSignal'] == true || (data['lat'] != null && data['lng'] != null),
      driverName: data['driver']?.toString(),
      location: data['location']?.toString() ?? data['address']?.toString(),
      isLive: data['isLive'] ?? true,
    );
  }

  // --- 3. TO MAP (Firestore & API Ready) ---
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'type': type,
      'lat': lat,
      'lng': lng,
      'speed': speed,
      'fuel': fuel,
      'heading': heading,
      'status': status,
      'vehicleReg': vehicleReg,
      'batteryLevel': batteryLevel,
      'gpsSignal': gpsSignal,
      'driverName': driverName,
      'location': location,
      'isLive': isLive,
      'lastUpdate': Timestamp.fromDate(lastUpdate), // Important for Firestore
    };
  }

  // --- 4. COPY WITH (State Management) ---
  VehicleModel copyWith({
    String? id,
    String? name,
    String? type,
    double? lat,
    double? lng,
    double? speed,
    double? fuel,
    double? heading,
    String? status,
    DateTime? lastUpdate,
    String? vehicleReg,
    double? batteryLevel,
    bool? gpsSignal,
    String? driverName,
    String? location,
    bool? isLive,
  }) {
    return VehicleModel(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      lat: lat ?? this.lat,
      lng: lng ?? this.lng,
      speed: speed ?? this.speed,
      fuel: fuel ?? this.fuel,
      heading: heading ?? this.heading,
      status: status ?? this.status,
      lastUpdate: lastUpdate ?? this.lastUpdate,
      vehicleReg: vehicleReg ?? this.vehicleReg,
      batteryLevel: batteryLevel ?? this.batteryLevel,
      gpsSignal: gpsSignal ?? this.gpsSignal,
      driverName: driverName ?? this.driverName,
      location: location ?? this.location,
      isLive: isLive ?? this.isLive,
    );
  }

  // --- 5. UI UTILITIES ---

  // Standardized Status string for UI display
  String get displayStatus {
    switch (status.toLowerCase()) {
      case 'moving':
      case 'running':
        return 'Moving';
      case 'idle':
      case 'stopped':
        return 'Idle';
      case 'parked':
        return 'Parked';
      case 'offline':
        return 'Offline';
      default:
        return status.capitalize();
    }
  }

  Color get statusColor {
    if (!isOnline) return Colors.grey;
    switch (status.toLowerCase()) {
      case 'moving':
      case 'running':
        return const Color(0xff10b981); // statusGreen
      case 'idle':
        return Colors.orangeAccent;
      case 'parked':
        return Colors.blueAccent;
      default:
        return Colors.white24;
    }
  }

  IconData get vehicleIcon {
    switch (type.toLowerCase()) {
      case 'bike':
        return Icons.two_wheeler;
      case 'car':
        return Icons.directions_car;
      case 'truck':
        return Icons.local_shipping;
      case 'auto':
        return Icons.electric_rickshaw;
      default:
        return Icons.directions_car;
    }
  }

  // Returns true if device updated in the last 5 minutes
  bool get isOnline => DateTime.now().difference(lastUpdate).inMinutes < 5;

  IconData? get statusIcon => null;

  double? get altitude => null;

  // --- PRIVATE HELPERS ---

  static String _getVehicleType(dynamic typeData) {
    final type = typeData.toString().toLowerCase();
    if (type.contains('bike') || type.contains('two')) return 'bike';
    if (type.contains('truck') || type.contains('lorry') || type.contains('heavy')) return 'truck';
    if (type.contains('car') || type.contains('sedan')) return 'car';
    if (type.contains('auto') || type.contains('rickshaw')) return 'auto';
    return 'car';
  }
  
  static String _getVehicleStatusFromGPS(Map<String, dynamic> data) {
    // If a string status is provided directly
    if (data['status'] != null) {
      final s = data['status'].toString().toLowerCase();
      if (s.contains('mov') || s.contains('run')) return 'moving';
      if (s.contains('stop') || s.contains('park')) return 'parked';
      if (s.contains('idle')) return 'idle';
    }
    
    // Fallback: Logic based on Ignition and Speed (Common for 2G/Protocol parsing)
    final bool? ignition = data['ignition'] ?? data['acc'];
    final double spd = (data['speed'] ?? data['velocity'] ?? 0.0).toDouble();
    
    if (spd > 2) return 'moving';
    if (ignition == true) return 'idle';
    return 'parked';
  }

  static DateTime _parseDateTime(dynamic value) {
    if (value == null) return DateTime.now();
    try {
      if (value is Timestamp) return value.toDate();
      if (value is DateTime) return value;
      if (value is String) return DateTime.tryParse(value) ?? DateTime.now();
      if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    } catch (e) {
      debugPrint("Date parse error: $e");
    }
    return DateTime.now();
  }
}

// String extension for capitalize
extension StringExtension on String {
  String capitalize() {
    if (isEmpty) return this;
    return "${this[0].toUpperCase()}${substring(1).toLowerCase()}";
  }
}