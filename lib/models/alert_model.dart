import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';

/// ==========================================
/// 1. ALERT ENUMS
/// ==========================================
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
}

/// ==========================================
/// 2. PRODUCTION ALERT THEME SYSTEM
/// ==========================================
class AlertTheme {
  final Color primary;
  final IconData materialIcon;
  final IconData lucideIcon;
  final String soundFile;

  const AlertTheme({
    required this.primary,
    required this.materialIcon,
    required this.lucideIcon,
    required this.soundFile,
  });

  static AlertTheme fromAlert(AlertModel alert) {
    switch (alert.type) {
      case AlertType.overspeed:
      case AlertType.powerCut:
      case AlertType.gpsLost:
        return const AlertTheme(
          primary: Colors.redAccent,
          materialIcon: Icons.warning,
          lucideIcon: LucideIcons.zap,
          soundFile: 'notification_critical.mp3',
        );
      case AlertType.geofenceExit:
      case AlertType.unauthorizedMovement:
        return const AlertTheme(
          primary: Colors.orangeAccent,
          materialIcon: Icons.security,
          lucideIcon: LucideIcons.shieldAlert,
          soundFile: 'notification_security.mp3',
        );
      case AlertType.ignitionOn:
      case AlertType.ignitionOff:
        return const AlertTheme(
          primary: Colors.blueAccent,
          materialIcon: Icons.flash_on,
          lucideIcon: LucideIcons.zap,
          soundFile: 'notification_ignition.mp3',
        );
      case AlertType.harshBraking:
      case AlertType.harshAcceleration:
        return const AlertTheme(
          primary: Colors.purpleAccent,
          materialIcon: Icons.speed,
          lucideIcon: LucideIcons.alertTriangle,
          soundFile: 'notification_harsh.mp3',
        );
      case AlertType.lowFuel:
      case AlertType.lowBattery:
        return const AlertTheme(
          primary: Colors.amberAccent,
          materialIcon: Icons.battery_alert,
          lucideIcon: LucideIcons.alertCircle,
          soundFile: 'notification_low.mp3',
        );
      case AlertType.geofenceEnter:
        return const AlertTheme(
          primary: Colors.greenAccent,
          materialIcon: Icons.check_circle,
          lucideIcon: LucideIcons.checkCircle2,
          soundFile: 'notification_ok.mp3',
        );
    }
  }

  // Legacy compatibility
  IconData get icon => materialIcon;
  Color get color => primary;
  String get sound => soundFile;
}

/// ==========================================
/// 3. ALERT MODEL
/// ==========================================
class AlertModel {
  final String id;
  final String vehicleId;
  final String vehicleName;
  final String vehicleReg;
  final String title;
  final String message;
  final AlertType type;
  final AlertPriority priority;
  final DateTime timestamp;
  final double? speed;
  final double? latitude;
  final double? longitude;
  bool isAcknowledged;
  bool isRead;

  AlertModel({
    required this.id,
    required this.vehicleId,
    required this.vehicleName,
    required this.vehicleReg,
    required this.title,
    required this.message,
    required this.type,
    required this.priority,
    required this.timestamp,
    this.speed,
    this.latitude,
    this.longitude,
    this.isAcknowledged = false,
    this.isRead = false,
  });

  /// ✅ SAFE JSON PARSING
  factory AlertModel.fromJson(Map<String, dynamic> json) {
    try {
      return AlertModel(
        id: json['id']?.toString() ?? 
            json['_id']?.toString() ?? 
            'alert_${DateTime.now().millisecondsSinceEpoch}',
        vehicleId: json['vehicleId']?.toString() ?? 
            json['deviceId']?.toString() ?? 
            '',
        vehicleName: json['vehicleName'] ?? 
            json['vehicle_name'] ?? 
            json['name'] ?? 
            'Unknown Vehicle',
        vehicleReg: json['vehicleReg']?.toString() ?? '',
        title: json['title'] ?? json['alert_title'] ?? 'Alert',
        message: json['message'] ?? json['description'] ?? '',
        type: _safeParseAlertType(json['type']),
        priority: _safeParseAlertPriority(json['priority']),
        timestamp: _safeParseTimestamp(json['timestamp'] ?? json['time'] ?? json['createdAt']),
        speed: (json['speed'] as num?)?.toDouble(),
        latitude: (json['latitude'] ?? json['lat']) as double?,
        longitude: (json['longitude'] ?? json['lng']) as double?,
        isAcknowledged: json['isAcknowledged'] ?? json['acknowledged'] ?? false,
        isRead: json['isRead'] ?? json['read'] ?? false,
      );
    } catch (e) {
      debugPrint('AlertModel parse error: $e');
      return AlertModel(
        id: 'error_${DateTime.now().millisecondsSinceEpoch}',
        vehicleId: '',
        vehicleName: 'Parse Error',
        vehicleReg: '',
        title: 'Data Error',
        message: 'Failed to parse alert data',
        type: AlertType.lowFuel,
        priority: AlertPriority.low,
        timestamp: DateTime.now(),
      );
    }
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'vehicleId': vehicleId,
        'vehicleName': vehicleName,
        'vehicleReg': vehicleReg,
        'title': title,
        'message': message,
        'type': type.name,
        'priority': priority.name,
        'timestamp': timestamp.toIso8601String(),
        'speed': speed,
        'latitude': latitude,
        'longitude': longitude,
        'isAcknowledged': isAcknowledged,
        'isRead': isRead,
      };

  // Firestore/Map compatibility
  factory AlertModel.fromMap(Map<String, dynamic> map) => AlertModel.fromJson(map);
  Map<String, dynamic> toMap() => toJson();

  // ✅ HELPER GETTERS
  AlertTheme get theme => AlertTheme.fromAlert(this);
  
  String get priorityText {
    switch (priority) {
      case AlertPriority.critical: return 'CRITICAL';
      case AlertPriority.high: return 'HIGH';
      case AlertPriority.medium: return 'MEDIUM';
      case AlertPriority.low: return 'LOW';
    }
  }

  Color get priorityColor {
    switch (priority) {
      case AlertPriority.critical: return Colors.redAccent;
      case AlertPriority.high: return Colors.orangeAccent;
      case AlertPriority.medium: return Colors.blueAccent;
      case AlertPriority.low: return Colors.grey;
    }
  }

  bool get isUrgent => priority == AlertPriority.critical || priority == AlertPriority.high;

  AlertModel copyWith({required bool isRead, required bool isAcknowledged}) {
    return AlertModel(
      id: id,
      vehicleId: vehicleId,
      vehicleName: vehicleName,
      vehicleReg: vehicleReg,
      title: title,
      message: message,
      type: type,
      priority: priority,
      timestamp: timestamp,
      speed: speed,
      latitude: latitude,
      longitude: longitude,
      isRead: isRead,
      isAcknowledged: isAcknowledged,
    );
  }
}

/// ==========================================
/// 4. SAFE PARSERS
/// ==========================================
AlertType _safeParseAlertType(dynamic value) {
  if (value == null) return AlertType.lowFuel;
  final str = value.toString().toLowerCase();
  return AlertType.values.firstWhere(
    (e) => str.contains(e.name.toLowerCase()),
    orElse: () => AlertType.lowFuel,
  );
}

AlertPriority _safeParseAlertPriority(dynamic value) {
  if (value == null) return AlertPriority.low;
  final str = value.toString().toLowerCase();
  return AlertPriority.values.firstWhere(
    (e) => str.contains(e.name.toLowerCase()),
    orElse: () => AlertPriority.low,
  );
}

DateTime _safeParseTimestamp(dynamic value) {
  try {
    if (value == null) return DateTime.now();
    if (value is DateTime) return value;
    if (value is String) return DateTime.parse(value);
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    return DateTime.now();
  } catch (e) {
    return DateTime.now();
  }
}