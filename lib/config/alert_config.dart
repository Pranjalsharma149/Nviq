// lib/config/alert_config.dart

import '../models/alert_model.dart';

/// 🔥 Central alert configuration for NVIQ Fleet System
class AlertConfig {
  // ───────────────── PRIORITY COLORS ─────────────────
  static const Map<String, int> priorityWeight = {
    'critical': 4,
    'high': 3,
    'medium': 2,
    'low': 1,
  };

  // UI colors (used in screens)
  static const Map<String, int> priorityColorHex = {
    'critical': 0xFFFF4D4D, // red
    'high': 0xFFFFA500,     // orange
    'medium': 0xFFFFD700,   // yellow
    'low': 0xFF3B82F6,      // blue
  };

  // ───────────────── ALERT TYPES ─────────────────
  static const List<String> supportedTypes = [
    'overspeed',
    'powerCut',
    'geofenceExit',
    'geofenceEnter',
    'unauthorizedMovement',
    'ignitionOn',
    'ignitionOff',
    'lowBattery',
    'gpsLost',
  ];

  // ───────────────── SOUND CONFIG ─────────────────
  static const double defaultVolume = 0.8;

  static const Map<String, bool> soundEnabledByPriority = {
    'critical': true,
    'high': true,
    'medium': false,
    'low': false,
  };

  // ───────────────── FILTER HELPERS ─────────────────

  /// Returns true if alert should trigger immediate notification
  static bool isUrgent(AlertModel alert) {
    return alert.priority.name == 'critical' ||
        alert.priority.name == 'high';
  }

  /// Returns numeric severity (higher = more important)
  static int severity(AlertModel alert) {
    return priorityWeight[alert.priority.name] ?? 1;
  }

  /// Check if alert should play sound
  static bool shouldPlaySound(AlertModel alert) {
    return soundEnabledByPriority[alert.priority.name] ?? false;
  }

  /// Get hex color for UI
  static int colorForPriority(String priority) {
    return priorityColorHex[priority] ?? 0xFF3B82F6;
  }

  // ───────────────── GROUPING ─────────────────

  static Map<String, List<AlertModel>> groupByPriority(
      List<AlertModel> alerts) {
    final Map<String, List<AlertModel>> grouped = {
      'critical': [],
      'high': [],
      'medium': [],
      'low': [],
    };

    for (final alert in alerts) {
      final key = alert.priority.name;
      grouped[key]?.add(alert);
    }

    return grouped;
  }

  // ───────────────── FILTERS ─────────────────

  static List<AlertModel> criticalOnly(List<AlertModel> alerts) {
    return alerts
        .where((a) => a.priority.name == 'critical')
        .toList();
  }

  static List<AlertModel> unreadOnly(List<AlertModel> alerts) {
    return alerts.where((a) => !a.isRead).toList();
  }

  static List<AlertModel> byType(
      List<AlertModel> alerts, String type) {
    return alerts.where((a) => a.type == type).toList();
  }

  static List<AlertModel> byPriority(
      List<AlertModel> alerts, String priority) {
    return alerts.where((a) => a.priority.name == priority).toList();
  }

  // ───────────────── DISPLAY HELPERS ─────────────────

  static String labelForType(String type) {
    switch (type) {
      case 'overspeed':
        return 'Overspeed Alert';
      case 'powerCut':
        return 'Power Cut';
      case 'geofenceExit':
        return 'Geofence Exit';
      case 'geofenceEnter':
        return 'Geofence Entry';
      case 'unauthorizedMovement':
        return 'Unauthorized Movement';
      case 'ignitionOn':
        return 'Ignition ON';
      case 'ignitionOff':
        return 'Ignition OFF';
      case 'lowBattery':
        return 'Low Battery';
      case 'gpsLost':
        return 'GPS Signal Lost';
      default:
        return 'Unknown Alert';
    }
  }

  static String iconForType(String type) {
    switch (type) {
      case 'overspeed':
        return 'speed';
      case 'powerCut':
        return 'power';
      case 'geofenceExit':
        return 'logout';
      case 'geofenceEnter':
        return 'login';
      case 'unauthorizedMovement':
        return 'warning';
      case 'ignitionOn':
        return 'key_on';
      case 'ignitionOff':
        return 'key_off';
      case 'lowBattery':
        return 'battery_low';
      case 'gpsLost':
        return 'gps_off';
      default:
        return 'alert';
    }
  }
}