// lib/services/fleet_analytics_service.dart

import 'dart:async';
import 'package:flutter/foundation.dart';

import '../models/vehicle_model.dart';
import '../config/analytics_config.dart';

// ─────────────────────────────────────────────────────────────────────────────
// FLEET ANALYTICS MODEL
// ─────────────────────────────────────────────────────────────────────────────

@immutable
class FleetAnalytics {
  final int totalVehicles;
  final int liveVehicles;
  final int movingVehicles;
  final int idleVehicles;
  final int offlineVehicles;
  final double avgSpeed;
  final double totalDistance;
  final int totalTrips;
  final double uptimePercentage;
  final double fuelEfficiency;
  final Map<String, int> vehiclesByType;
  final Map<String, int> alertsByPriority;
  final DateTime lastUpdated;

  const FleetAnalytics({
    required this.totalVehicles,
    required this.liveVehicles,
    required this.movingVehicles,
    required this.idleVehicles,
    required this.offlineVehicles,
    required this.avgSpeed,
    required this.totalDistance,
    required this.totalTrips,
    required this.uptimePercentage,
    required this.fuelEfficiency,
    required this.vehiclesByType,
    required this.alertsByPriority,
    required this.lastUpdated,
  });

  /// SAFE EMPTY STATE (FIXED)
  factory FleetAnalytics.empty() {
    return FleetAnalytics(
      totalVehicles: 0,
      liveVehicles: 0,
      movingVehicles: 0,
      idleVehicles: 0,
      offlineVehicles: 0,
      avgSpeed: 0.0,
      totalDistance: 0.0,
      totalTrips: 0,
      uptimePercentage: 0.0,
      fuelEfficiency: 0.0,
      vehiclesByType: const {},
      alertsByPriority: const {},
      lastUpdated: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  FleetAnalytics copyWith({
    int? totalVehicles,
    int? liveVehicles,
    int? movingVehicles,
    int? idleVehicles,
    int? offlineVehicles,
    double? avgSpeed,
    double? totalDistance,
    int? totalTrips,
    double? uptimePercentage,
    double? fuelEfficiency,
    Map<String, int>? vehiclesByType,
    Map<String, int>? alertsByPriority,
    DateTime? lastUpdated,
  }) {
    return FleetAnalytics(
      totalVehicles: totalVehicles ?? this.totalVehicles,
      liveVehicles: liveVehicles ?? this.liveVehicles,
      movingVehicles: movingVehicles ?? this.movingVehicles,
      idleVehicles: idleVehicles ?? this.idleVehicles,
      offlineVehicles: offlineVehicles ?? this.offlineVehicles,
      avgSpeed: avgSpeed ?? this.avgSpeed,
      totalDistance: totalDistance ?? this.totalDistance,
      totalTrips: totalTrips ?? this.totalTrips,
      uptimePercentage: uptimePercentage ?? this.uptimePercentage,
      fuelEfficiency: fuelEfficiency ?? this.fuelEfficiency,
      vehiclesByType: vehiclesByType ?? this.vehiclesByType,
      alertsByPriority: alertsByPriority ?? this.alertsByPriority,
      lastUpdated: lastUpdated ?? this.lastUpdated,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// SERVICE
// ─────────────────────────────────────────────────────────────────────────────

class FleetAnalyticsService {
  final AnalyticsConfig _config;

  FleetAnalytics _current = FleetAnalytics.empty();

  Timer? _timer;
  bool _pending = false;

  FleetAnalyticsService({
    AnalyticsConfig? config,
  }) : _config = config ?? AnalyticsConfig.defaultConfig();

  /// incremental update
  void incrementalUpdate(List<VehicleModel> vehicles) {
    if (!_config.enabled) return;

    if (_pending) return;

    _pending = true;

    _timer?.cancel();
    _timer = Timer(_config.updateThrottleDuration, () {
      _pending = false;
      _current = _calculate(vehicles);
    });
  }

  /// full calculation
  FleetAnalytics calculate(List<VehicleModel> vehicles) {
    _current = _calculate(vehicles);
    return _current;
  }

  FleetAnalytics get current => _current;

  FleetAnalytics _calculate(List<VehicleModel> vehicles) {
    if (vehicles.isEmpty) return FleetAnalytics.empty();

    int live = 0;
    int moving = 0;
    int idle = 0;
    int offline = 0;
    double speedSum = 0;
    int speedCount = 0;

    final typeMap = <String, int>{};

    for (final v in vehicles) {
      if (v.isOnline) {
        live++;

        if (v.status == VehicleStatus.moving) {
          moving++;
          speedSum += v.speed;
          speedCount++;
        } else {
          idle++;
        }
      } else {
        offline++;
      }

      typeMap[v.type.name] = (typeMap[v.type.name] ?? 0) + 1;
    }

    return FleetAnalytics(
      totalVehicles: vehicles.length,
      liveVehicles: live,
      movingVehicles: moving,
      idleVehicles: idle,
      offlineVehicles: offline,
      avgSpeed: speedCount == 0 ? 0 : speedSum / speedCount,
      totalDistance: 0,
      totalTrips: 0,
      uptimePercentage: live == 0 ? 0 : (live / vehicles.length) * 100,
      fuelEfficiency: 0,
      vehiclesByType: typeMap,
      alertsByPriority: const {},
      lastUpdated: DateTime.now().toUtc(),
    );
  }

  void dispose() {
    _timer?.cancel();
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// EXTENSIONS (FIXED)
// ─────────────────────────────────────────────────────────────────────────────

extension FleetAnalyticsExtensions on FleetAnalytics {
  bool get isRecent =>
      DateTime.now().difference(lastUpdated).inSeconds < 60;

  String get formattedUptime => '${uptimePercentage.toStringAsFixed(1)}%';

  String get formattedFuelEfficiency =>
      '${fuelEfficiency.toStringAsFixed(1)} km/L';
}

extension VehicleAnalyticsExtensions on VehicleModel {
  bool get isContributingToUptime =>
      isOnline &&
      (status == VehicleStatus.moving ||
          status == VehicleStatus.idle);
}