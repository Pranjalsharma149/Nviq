// lib/services/alert_service.dart
//
// Real-time alert detection engine.
// Listens to every vehicleMovement socket event from WanWay/IOP GPS
// and fires alerts into FleetProvider when thresholds are crossed.
//
// Alerts generated here:
//   • Overspeed          (speed > 80 km/h)
//   • Extreme overspeed  (speed > 120 km/h)
//   • Harsh braking      (speed drops > 30 km/h in one tick)
//   • Harsh acceleration (speed rises > 30 km/h in one tick)
//   • Long idling        (engine on, speed = 0 for > 10 min)
//   • Parking detected   (ignition off, vehicle stopped)
//   • Geofence exit      (forwarded from backend socket event)
//   • Power cut          (forwarded from backend socket event)
//   • GPS lost           (no position update > 5 min)
//   • Unauthorized move  (movement detected outside working hours)

import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/alert_model.dart';
import '../models/vehicle_model.dart';

// ── Per-vehicle runtime state used for threshold detection ────────────────────
class _VehicleAlertState {
  double   lastSpeed    = 0;
  DateTime? idleStart;          // when speed first hit 0 with engine on
  DateTime? lastGpsUpdate;      // last time we got a valid position
  bool     wasParked    = false; // true if we already fired a parking alert
  bool     overSpeedActive   = false;
  bool     extremeSpeedActive = false;
  bool     idleAlertFired    = false;
  bool     gpsLostFired      = false;
}

typedef AlertCallback = void Function(AlertModel alert);

class AlertService {
  static final AlertService _i = AlertService._();
  factory AlertService() => _i;
  AlertService._();

  // ── Configuration ─────────────────────────────────────────────────────────
  static const _overspeedThreshold      = 80.0;   // km/h
  static const _extremeSpeedThreshold   = 120.0;  // km/h
  static const _harshDeltaThreshold     = 30.0;   // km/h per tick
  static const _idleMinutes             = 10;      // minutes before idle alert
  static const _gpsLostMinutes          = 5;       // minutes before GPS lost alert
  static const _workingHoursStart       = 8;       // 08:00
  static const _workingHoursEnd         = 20;      // 20:00

  // ── State ─────────────────────────────────────────────────────────────────
  final Map<String, _VehicleAlertState> _states = {};
  AlertCallback? _onAlert;
  Timer? _periodicTimer;

  // ── Init / dispose ─────────────────────────────────────────────────────────
  void init(AlertCallback onAlert) {
    _onAlert = onAlert;
    // Periodic check for GPS-lost (can't detect from movement events alone)
    _periodicTimer?.cancel();
    _periodicTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      _checkGpsLost();
    });
    debugPrint('✅ AlertService initialised');
  }

  void dispose() {
    _periodicTimer?.cancel();
    _onAlert = null;
    _states.clear();
  }

  // ── Main entry point: call this from FleetProvider._onMovement ─────────────
  void processMovement(Map<String, dynamic> data, VehicleModel vehicle) {
    final id    = vehicle.id;
    final speed = (data['speed'] as num?)?.toDouble() ?? vehicle.speed;
    final acc   = data['accStatus'] as bool? ?? (speed > 0);
    final now   = DateTime.now();

    final state = _states.putIfAbsent(id, () => _VehicleAlertState());
    state.lastGpsUpdate = now;

    // Reset GPS lost flag when we get a fresh update
    if (state.gpsLostFired) state.gpsLostFired = false;

    // ── 1. Extreme overspeed ────────────────────────────────────────────────
    if (speed >= _extremeSpeedThreshold) {
      if (!state.extremeSpeedActive) {
        state.extremeSpeedActive = true;
        state.overSpeedActive    = true; // also counts as overspeed
        _fire(_build(
          vehicle: vehicle,
          type:     AlertType.extremeOverspeed,
          priority: AlertPriority.critical,
          title:    'Extreme Overspeed!',
          message:  '${vehicle.displayName} is travelling at '
                    '${speed.toStringAsFixed(0)} km/h — '
                    'well above the safe limit.',
          speed:    speed,
          lat:      data['lat'] as double?,
          lng:      data['lng'] as double?,
        ));
      }
    } else {
      state.extremeSpeedActive = false;

      // ── 2. Overspeed ──────────────────────────────────────────────────────
      if (speed >= _overspeedThreshold) {
        if (!state.overSpeedActive) {
          state.overSpeedActive = true;
          _fire(_build(
            vehicle: vehicle,
            type:     AlertType.overspeed,
            priority: AlertPriority.high,
            title:    'Overspeed Alert',
            message:  '${vehicle.displayName} exceeded speed limit — '
                      '${speed.toStringAsFixed(0)} km/h '
                      '(limit: ${_overspeedThreshold.toInt()} km/h).',
            speed:    speed,
            lat:      data['lat'] as double?,
            lng:      data['lng'] as double?,
          ));
        }
      } else {
        state.overSpeedActive = false;
      }
    }

    // ── 3. Harsh braking ───────────────────────────────────────────────────
    final delta = speed - state.lastSpeed;
    if (delta < -_harshDeltaThreshold && state.lastSpeed > 10) {
      _fire(_build(
        vehicle: vehicle,
        type:     AlertType.harshBraking,
        priority: AlertPriority.high,
        title:    'Harsh Braking Detected',
        message:  '${vehicle.displayName} decelerated suddenly from '
                  '${state.lastSpeed.toStringAsFixed(0)} to '
                  '${speed.toStringAsFixed(0)} km/h.',
        speed:    state.lastSpeed,
        lat:      data['lat'] as double?,
        lng:      data['lng'] as double?,
      ));
    }

    // ── 4. Harsh acceleration ──────────────────────────────────────────────
    if (delta > _harshDeltaThreshold && state.lastSpeed < 100) {
      _fire(_build(
        vehicle: vehicle,
        type:     AlertType.harshAcceleration,
        priority: AlertPriority.medium,
        title:    'Harsh Acceleration Detected',
        message:  '${vehicle.displayName} accelerated rapidly from '
                  '${state.lastSpeed.toStringAsFixed(0)} to '
                  '${speed.toStringAsFixed(0)} km/h.',
        speed:    speed,
        lat:      data['lat'] as double?,
        lng:      data['lng'] as double?,
      ));
    }

    state.lastSpeed = speed;

    // ── 5. Idling ──────────────────────────────────────────────────────────
    if (speed < 2 && acc) {
      // Engine on, not moving
      state.idleStart ??= now;
      final idleDuration = now.difference(state.idleStart!);
      if (idleDuration.inMinutes >= _idleMinutes && !state.idleAlertFired) {
        state.idleAlertFired = true;
        _fire(_build(
          vehicle: vehicle,
          type:     AlertType.idling,
          priority: AlertPriority.medium,
          title:    'Engine Idling Too Long',
          message:  '${vehicle.displayName} has been idling for '
                    '${idleDuration.inMinutes} minutes — '
                    'wasting fuel.',
          speed:    0,
          lat:      data['lat'] as double?,
          lng:      data['lng'] as double?,
        ));
      }
    } else {
      // Reset idle tracking when moving or engine off
      if (state.idleStart != null) {
        state.idleStart      = null;
        state.idleAlertFired = false;
      }
    }

    // ── 6. Parking detected ────────────────────────────────────────────────
    final isParked = speed < 2 && !acc;
    if (isParked && !state.wasParked) {
      state.wasParked = true;
      _fire(_build(
        vehicle: vehicle,
        type:     AlertType.parking,
        priority: AlertPriority.low,
        title:    'Vehicle Parked',
        message:  '${vehicle.displayName} has been parked '
                  '(ignition off).',
        speed:    0,
        lat:      data['lat'] as double?,
        lng:      data['lng'] as double?,
      ));
    } else if (!isParked) {
      state.wasParked = false;
    }

    // ── 7. Unauthorized movement (after hours) ────────────────────────────
    final hour = now.toLocal().hour;
    final afterHours = hour < _workingHoursStart || hour >= _workingHoursEnd;
    if (afterHours && speed > 5) {
      _fire(_build(
        vehicle: vehicle,
        type:     AlertType.unauthorizedMovement,
        priority: AlertPriority.critical,
        title:    'After-Hours Movement!',
        message:  '${vehicle.displayName} is moving outside working hours '
                  '(${now.toLocal().hour}:${now.toLocal().minute.toString().padLeft(2,'0')}) '
                  'at ${speed.toStringAsFixed(0)} km/h.',
        speed:    speed,
        lat:      data['lat'] as double?,
        lng:      data['lng'] as double?,
      ));
    }
  }

  // ── Process backend-generated alerts (from socket newAlert event) ──────────
  // Backend fires: geofenceExit, powerCut, lowBattery, lowFuel, etc.
  // We just forward them directly — no client-side detection needed.
  void processBackendAlert(AlertModel alert) {
    _fire(alert);
  }

  // ── Periodic GPS lost check ────────────────────────────────────────────────
  void _checkGpsLost() {
    final now = DateTime.now();
    for (final entry in _states.entries) {
      final state = entry.value;
      if (state.lastGpsUpdate == null) continue;
      if (state.gpsLostFired) continue;

      final diff = now.difference(state.lastGpsUpdate!);
      if (diff.inMinutes >= _gpsLostMinutes) {
        state.gpsLostFired = true;
        // We don't have vehicle details here, just fire a minimal alert
        _onAlert?.call(AlertModel(
          id:         '${entry.key}_gpslost_${now.millisecondsSinceEpoch}',
          vehicleId:  entry.key,
          vehicleReg: 'Unknown',
          title:      'GPS Signal Lost',
          message:    'No location update received for '
                      '${diff.inMinutes} minutes.',
          type:       AlertType.gpsLost,
          priority:   AlertPriority.high,
          timestamp:  now,
        ));
      }
    }
  }

  // ── Cooldown tracking — prevents alert spam ────────────────────────────────
  final Map<String, DateTime> _lastFired = {};
  static const _cooldowns = {
    AlertType.overspeed:           Duration(minutes: 5),
    AlertType.extremeOverspeed:    Duration(minutes: 2),
    AlertType.harshBraking:        Duration(seconds: 30),
    AlertType.harshAcceleration:   Duration(seconds: 30),
    AlertType.idling:              Duration(minutes: 30),
    AlertType.parking:             Duration(hours: 1),
    AlertType.unauthorizedMovement:Duration(minutes: 10),
    AlertType.gpsLost:             Duration(minutes: 30),
  };

  void _fire(AlertModel alert) {
    final key      = '${alert.vehicleId}_${alert.type.name}';
    final cooldown = _cooldowns[alert.type] ?? const Duration(minutes: 1);
    final last     = _lastFired[key];

    if (last != null && DateTime.now().difference(last) < cooldown) {
      debugPrint('🔕 Alert suppressed (cooldown): ${alert.type.name} '
                 'for ${alert.vehicleId}');
      return;
    }

    _lastFired[key] = DateTime.now();
    debugPrint('🚨 Alert fired: ${alert.type.name} — ${alert.message}');
    _onAlert?.call(alert);
  }

  // ── Build helper ──────────────────────────────────────────────────────────
  AlertModel _build({
    required VehicleModel vehicle,
    required AlertType    type,
    required AlertPriority priority,
    required String       title,
    required String       message,
    double?  speed,
    double?  lat,
    double?  lng,
  }) => AlertModel(
    id:          '${vehicle.id}_${type.name}_'
                 '${DateTime.now().millisecondsSinceEpoch}',
    vehicleId:   vehicle.id,
    vehicleReg:  vehicle.vehicleReg ?? vehicle.name,
    vehicleName: vehicle.displayName,
    title:       title,
    message:     message,
    type:        type,
    priority:    priority,
    timestamp:   DateTime.now(),
    latitude:    lat ?? vehicle.lat,
    longitude:   lng ?? vehicle.lng,
    speed:       speed,
    pocName:     vehicle.pocName,
    pocContact:  vehicle.pocContact,
  );

  /// Call this when a vehicle is removed from fleet
  void clearVehicle(String vehicleId) {
    _states.remove(vehicleId);
    _lastFired.removeWhere((k, _) => k.startsWith('${vehicleId}_'));
  }
}