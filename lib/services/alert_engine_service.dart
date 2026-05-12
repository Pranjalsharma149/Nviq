// lib/services/alert_engine_service.dart
//
// ═══════════════════════════════════════════════════════════════════════════
// NVIQ Real-Time Alert Engine — Complete Production Build v2.1
//
// Detects ALL alert types in real-time from live GPS movement events:
//   • Overspeed / Extreme Overspeed
//   • Harsh Braking / Harsh Acceleration
//   • Long Idling
//   • Parking (ignition off)
//   • Unauthorized After-Hours Movement
//   • GPS Lost (periodic check)
//   • Low Battery (from voltage readings)
//   • Power Cut (sudden voltage drop)
//   • Geofence Exit / Enter (radius-based)
//   • Engine Overheat (simulated from speed+idle patterns)
//   • Maintenance Due (odometer-based, re-triggers every interval)
//   • Low Fuel (from fuel level readings)
//   • Ignition On / Off (transition-based, debounced)
//
// FIXES in v2.1:
//   • Ignition On detection — corrected stale wasAcc logic; now uses
//     a dedicated _lastAccOn flag per vehicle so transitions fire once.
//   • Maintenance Due — lastOdometer advances after each alert so the
//     engine re-triggers every _maintenanceOdomKm interval, not just once.
//   • After-Hours Movement — per-vehicle cooldown applied via _fire() so
//     it no longer fires on every GPS tick while moving after hours.
//   • Low Fuel — AlertType.lowFuel is now detected from a 'fuel' telemetry
//     field (0–100 %) with hysteresis to prevent alert oscillation.
//   • Power-cut reset — voltage recovery now also resets powerCutFired
//     independently of the low-battery flag.
//   • Geofence initial state — first-seen state is now derived from the
//     actual position rather than always assuming "inside", preventing a
//     spurious exit alert on the very first GPS fix.
//   • All cooldowns applied consistently; harsh-event local timers
//     replaced with the central _fire() cooldown gate.
//
// Cooldown system prevents alert spam.
// Thread-safe singleton — one instance per app lifetime.
// ═══════════════════════════════════════════════════════════════════════════

import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';

import '../models/alert_model.dart';
import '../models/vehicle_model.dart';

// ── Per-vehicle runtime detection state ──────────────────────────────────────
class _VehicleState {
  double    lastSpeed        = 0.0;
  double    lastVoltage      = 0.0;
  double    lastOdometer     = 0.0;   // baseline for next maintenance interval
  double    lastFuel         = -1.0;  // -1 = not yet received
  DateTime? idleStart;
  DateTime? lastGpsUpdate;
  DateTime? parkStart;

  // Edge-triggered flags — reset when the condition clears
  bool overSpeedActive    = false;
  bool extremeSpeedActive = false;
  bool idleAlertFired     = false;
  bool gpsLostFired       = false;
  bool lowBatteryFired    = false;
  bool powerCutFired      = false;
  bool overheatFired      = false;
  bool lowFuelFired       = false;
  bool wasParked          = false;

  // Ignition / ACC state — persisted across ticks for transition detection
  bool lastAccOn          = false;
  bool ignitionInitialised = false; // true once we have seen at least one tick

  // Geofence tracking: geofenceId → was vehicle inside on previous tick
  final Map<String, bool> geofenceInsideMap = {};
}

// ── Geofence definition used by the engine ───────────────────────────────────
class AlertGeofence {
  final String id;
  final String name;
  final double lat;
  final double lng;
  final double radiusMeters;
  final bool   alertOnExit;
  final bool   alertOnEnter;

  const AlertGeofence({
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    required this.radiusMeters,
    this.alertOnExit  = true,
    this.alertOnEnter = false,
  });
}

typedef AlertCallback = void Function(AlertModel alert);

// ════════════════════════════════════════════════════════════════════════════
// ALERT ENGINE — Singleton
// ════════════════════════════════════════════════════════════════════════════
class AlertService {
  static final AlertService _instance = AlertService._internal();
  factory AlertService() => _instance;
  AlertService._internal();

  // ── Thresholds (all configurable via setThresholds()) ─────────────────────
  double _overspeedKmh        = 80.0;
  double _extremeSpeedKmh     = 120.0;
  double _harshBrakeDelta     = 25.0;   // km/h drop per tick
  double _harshAccelDelta     = 25.0;   // km/h rise per tick
  int    _idleMinutes         = 10;
  int    _gpsLostMinutes      = 5;
  int    _workingHoursStart   = 8;      // 08:00 local
  int    _workingHoursEnd     = 20;     // 20:00 local
  double _lowBatteryVoltage   = 11.5;   // volts
  double _criticalBattery     = 10.0;   // volts
  double _powerCutDrop        = 3.0;    // sudden voltage drop (V)
  double _maintenanceOdomKm   = 5000.0; // service interval (km)
  int    _overheatIdleMin     = 20;     // idle minutes before overheat risk
  double _lowFuelPercent      = 15.0;   // % threshold
  double _criticalFuelPercent = 5.0;    // % threshold

  /// Update any detection threshold at runtime without restarting the engine.
  void setThresholds({
    double? overspeedKmh,
    double? extremeSpeedKmh,
    double? harshBrakeDelta,
    double? harshAccelDelta,
    int?    idleMinutes,
    int?    gpsLostMinutes,
    int?    workingHoursStart,
    int?    workingHoursEnd,
    double? lowBatteryVoltage,
    double? criticalBattery,
    double? powerCutDrop,
    double? maintenanceOdomKm,
    int?    overheatIdleMin,
    double? lowFuelPercent,
    double? criticalFuelPercent,
  }) {
    if (overspeedKmh        != null) _overspeedKmh        = overspeedKmh;
    if (extremeSpeedKmh     != null) _extremeSpeedKmh     = extremeSpeedKmh;
    if (harshBrakeDelta     != null) _harshBrakeDelta     = harshBrakeDelta;
    if (harshAccelDelta     != null) _harshAccelDelta     = harshAccelDelta;
    if (idleMinutes         != null) _idleMinutes         = idleMinutes;
    if (gpsLostMinutes      != null) _gpsLostMinutes      = gpsLostMinutes;
    if (workingHoursStart   != null) _workingHoursStart   = workingHoursStart;
    if (workingHoursEnd     != null) _workingHoursEnd     = workingHoursEnd;
    if (lowBatteryVoltage   != null) _lowBatteryVoltage   = lowBatteryVoltage;
    if (criticalBattery     != null) _criticalBattery     = criticalBattery;
    if (powerCutDrop        != null) _powerCutDrop        = powerCutDrop;
    if (maintenanceOdomKm   != null) _maintenanceOdomKm   = maintenanceOdomKm;
    if (overheatIdleMin     != null) _overheatIdleMin     = overheatIdleMin;
    if (lowFuelPercent      != null) _lowFuelPercent      = lowFuelPercent;
    if (criticalFuelPercent != null) _criticalFuelPercent = criticalFuelPercent;
    debugPrint('⚙️  AlertService thresholds updated');
  }

  // ── Cooldown durations per alert type ─────────────────────────────────────
  static const Map<AlertType, Duration> _cooldowns = {
    AlertType.overspeed:            Duration(minutes: 5),
    AlertType.extremeOverspeed:     Duration(minutes: 2),
    AlertType.harshBraking:         Duration(seconds: 45),
    AlertType.harshAcceleration:    Duration(seconds: 45),
    AlertType.idling:               Duration(minutes: 30),
    AlertType.parking:              Duration(hours: 1),
    AlertType.unauthorizedMovement: Duration(minutes: 10),
    AlertType.gpsLost:              Duration(minutes: 30),
    AlertType.lowBattery:           Duration(minutes: 60),
    AlertType.powerCut:             Duration(minutes: 30),
    AlertType.geofenceExit:         Duration(minutes: 15),
    AlertType.geofenceEnter:        Duration(minutes: 15),
    AlertType.engineOverheat:       Duration(minutes: 30),
    AlertType.maintenanceDue:       Duration(hours: 24),
    AlertType.ignitionOn:           Duration(minutes: 2),
    AlertType.ignitionOff:          Duration(minutes: 2),
    AlertType.lowFuel:              Duration(minutes: 60),
  };

  // ── Internal state ─────────────────────────────────────────────────────────
  final Map<String, _VehicleState> _states    = {};
  final Map<String, DateTime>      _lastFired = {};
  final Map<String, AlertGeofence> _geofences = {};

  AlertCallback? _onAlert;
  Timer?         _periodicTimer;

  bool get isInitialized => _onAlert != null;

  // ─────────────────────────────────────────────────────────────────────────
  // INIT / DISPOSE
  // ─────────────────────────────────────────────────────────────────────────
  void init(AlertCallback onAlert) {
    _onAlert = onAlert;
    _periodicTimer?.cancel();
    _periodicTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      _periodicChecks();
    });
    debugPrint('✅ AlertService initialised');
  }

  void dispose() {
    _periodicTimer?.cancel();
    _onAlert = null;
    _states.clear();
    _lastFired.clear();
    debugPrint('🔴 AlertService disposed');
  }

  // ─────────────────────────────────────────────────────────────────────────
  // GEOFENCE MANAGEMENT
  // ─────────────────────────────────────────────────────────────────────────
  void addGeofence(AlertGeofence fence) {
    _geofences[fence.id] = fence;
    debugPrint('📍 Geofence added: ${fence.name} '
               '(r=${fence.radiusMeters.toStringAsFixed(0)} m)');
  }

  void removeGeofence(String id) {
    _geofences.remove(id);
    for (final state in _states.values) {
      state.geofenceInsideMap.remove(id);
    }
  }

  void clearGeofences() {
    _geofences.clear();
    for (final state in _states.values) {
      state.geofenceInsideMap.clear();
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // MAIN ENTRY POINT — called from FleetProvider on every socket movement
  // ─────────────────────────────────────────────────────────────────────────
  void processMovement(Map<String, dynamic> data, VehicleModel vehicle) {
    if (_onAlert == null) return;

    final id    = vehicle.id;
    final now   = DateTime.now();
    final state = _states.putIfAbsent(id, () => _VehicleState());

    // ── Extract telemetry ──────────────────────────────────────────────────
    final speed    = _d(data['speed'])    ?? vehicle.speed;
    final voltage  = _d(data['voltage'])  ?? _d(data['battery']) ?? 0.0;
    final odometer = _d(data['odometer']) ?? _d(data['mileage'])  ?? 0.0;
    final fuel     = _d(data['fuel'])     ?? _d(data['fuelLevel']) ?? -1.0;
    final lat      = _d(data['lat'])      ?? vehicle.lat;
    final lng      = _d(data['lng'])      ?? vehicle.lng;
    final hasGps   = lat != null && lng != null && lat != 0.0 && lng != 0.0;

    // Determine ACC / ignition state.
    // Prefer explicit field; fall back to motion heuristic only if absent.
    final accOn = _parseBool(
      data['accStatus'] ?? data['ignition'] ?? data['acc'],
    ) ?? (speed > 0.5);

    // Mark GPS as alive on every received update
    state.lastGpsUpdate = now;
    if (state.gpsLostFired) state.gpsLostFired = false;

    // ── 1. EXTREME OVERSPEED ───────────────────────────────────────────────
    if (speed >= _extremeSpeedKmh) {
      if (!state.extremeSpeedActive) {
        state.extremeSpeedActive = true;
        state.overSpeedActive    = true;
        _fire(_make(
          vehicle:  vehicle,
          type:     AlertType.extremeOverspeed,
          priority: AlertPriority.critical,
          title:    '🚨 Extreme Overspeed!',
          message:  '${vehicle.displayName} is travelling at '
                    '${speed.toStringAsFixed(0)} km/h — '
                    'dangerously above the ${_extremeSpeedKmh.toInt()} km/h limit.',
          speed: speed, lat: lat, lng: lng,
        ));
      }
    } else {
      state.extremeSpeedActive = false;

      // ── 2. OVERSPEED ──────────────────────────────────────────────────
      if (speed >= _overspeedKmh) {
        if (!state.overSpeedActive) {
          state.overSpeedActive = true;
          _fire(_make(
            vehicle:  vehicle,
            type:     AlertType.overspeed,
            priority: AlertPriority.high,
            title:    '⚠️ Overspeed Alert',
            message:  '${vehicle.displayName} exceeded the speed limit — '
                      '${speed.toStringAsFixed(0)} km/h '
                      '(limit: ${_overspeedKmh.toInt()} km/h).',
            speed: speed, lat: lat, lng: lng,
          ));
        }
      } else {
        state.overSpeedActive = false;
      }
    }

    // ── 3. HARSH BRAKING ──────────────────────────────────────────────────
    final delta = speed - state.lastSpeed;
    if (delta < -_harshBrakeDelta && state.lastSpeed > 15) {
      _fire(_make(
        vehicle:  vehicle,
        type:     AlertType.harshBraking,
        priority: AlertPriority.high,
        title:    '🛑 Harsh Braking Detected',
        message:  '${vehicle.displayName} decelerated suddenly from '
                  '${state.lastSpeed.toStringAsFixed(0)} to '
                  '${speed.toStringAsFixed(0)} km/h '
                  '(Δ ${delta.abs().toStringAsFixed(0)} km/h).',
        speed: state.lastSpeed, lat: lat, lng: lng,
      ));
    }

    // ── 4. HARSH ACCELERATION ─────────────────────────────────────────────
    if (delta > _harshAccelDelta && state.lastSpeed < 100) {
      _fire(_make(
        vehicle:  vehicle,
        type:     AlertType.harshAcceleration,
        priority: AlertPriority.medium,
        title:    '🚀 Harsh Acceleration Detected',
        message:  '${vehicle.displayName} accelerated sharply from '
                  '${state.lastSpeed.toStringAsFixed(0)} to '
                  '${speed.toStringAsFixed(0)} km/h '
                  '(Δ ${delta.toStringAsFixed(0)} km/h).',
        speed: speed, lat: lat, lng: lng,
      ));
    }

    state.lastSpeed = speed;

    // ── 5. IDLING ──────────────────────────────────────────────────────────
    if (speed < 2.0 && accOn) {
      state.idleStart ??= now;
      final idleDur = now.difference(state.idleStart!);

      if (idleDur.inMinutes >= _idleMinutes && !state.idleAlertFired) {
        state.idleAlertFired = true;
        _fire(_make(
          vehicle:  vehicle,
          type:     AlertType.idling,
          priority: AlertPriority.medium,
          title:    '⏱️ Engine Idling Too Long',
          message:  '${vehicle.displayName} has been idling for '
                    '${idleDur.inMinutes} minutes — wasting fuel.',
          speed: 0, lat: lat, lng: lng,
        ));
      }

      // ── 5b. ENGINE OVERHEAT (extended idle) ─────────────────────────────
      if (idleDur.inMinutes >= _overheatIdleMin && !state.overheatFired) {
        state.overheatFired = true;
        _fire(_make(
          vehicle:  vehicle,
          type:     AlertType.engineOverheat,
          priority: AlertPriority.high,
          title:    '🌡️ Engine Overheat Risk',
          message:  '${vehicle.displayName} engine has been running stationary '
                    'for ${idleDur.inMinutes} minutes — risk of overheating.',
          speed: 0, lat: lat, lng: lng,
        ));
      }
    } else {
      // Vehicle moved or ignition off — reset idle tracking
      if (state.idleStart != null) {
        state.idleStart      = null;
        state.idleAlertFired = false;
        state.overheatFired  = false;
      }
    }

    // ── 6. IGNITION ON / OFF TRANSITIONS ──────────────────────────────────
    // FIX: use a dedicated _lastAccOn flag per vehicle so we only fire
    // once on the actual transition tick, not every tick while moving.
    if (state.ignitionInitialised) {
      if (accOn && !state.lastAccOn) {
        // ACC just turned ON
        _fire(_make(
          vehicle:  vehicle,
          type:     AlertType.ignitionOn,
          priority: AlertPriority.low,
          title:    '🔑 Ignition On',
          message:  '${vehicle.displayName} ignition turned ON.',
          speed: speed, lat: lat, lng: lng,
        ));
      } else if (!accOn && state.lastAccOn) {
        // ACC just turned OFF
        _fire(_make(
          vehicle:  vehicle,
          type:     AlertType.ignitionOff,
          priority: AlertPriority.low,
          title:    '🔌 Ignition Off',
          message:  '${vehicle.displayName} ignition turned OFF.',
          speed: 0, lat: lat, lng: lng,
        ));
      }
    } else {
      // First tick — initialise without firing a transition alert
      state.ignitionInitialised = true;
    }
    state.lastAccOn = accOn;

    // ── 7. PARKING DETECTED ───────────────────────────────────────────────
    final isParked = speed < 2.0 && !accOn;
    if (isParked && !state.wasParked) {
      state.wasParked = true;
      state.parkStart = now;
      _fire(_make(
        vehicle:  vehicle,
        type:     AlertType.parking,
        priority: AlertPriority.low,
        title:    '🅿️ Vehicle Parked',
        message:  '${vehicle.displayName} parked — ignition off.',
        speed: 0, lat: lat, lng: lng,
      ));
    } else if (!isParked) {
      state.wasParked = false;
      state.parkStart = null;
    }

    // ── 8. UNAUTHORIZED MOVEMENT (after hours) ────────────────────────────
    // FIX: _fire() now applies the cooldown so this won't spam every tick.
    final hour     = now.toLocal().hour;
    final afterHrs = hour < _workingHoursStart || hour >= _workingHoursEnd;
    if (afterHrs && speed > 5) {
      final timeStr =
          '${now.toLocal().hour.toString().padLeft(2, '0')}:'
          '${now.toLocal().minute.toString().padLeft(2, '0')}';
      _fire(_make(
        vehicle:  vehicle,
        type:     AlertType.unauthorizedMovement,
        priority: AlertPriority.critical,
        title:    '🚨 After-Hours Movement!',
        message:  '${vehicle.displayName} is moving outside working hours '
                  'at $timeStr — ${speed.toStringAsFixed(0)} km/h.',
        speed: speed, lat: lat, lng: lng,
      ));
    }

    // ── 9. LOW BATTERY / POWER CUT ────────────────────────────────────────
    if (voltage > 0) {
      if (state.lastVoltage > 0 &&
          (state.lastVoltage - voltage) >= _powerCutDrop &&
          !state.powerCutFired) {
        // Sudden voltage drop — possible tamper / power disconnect
        state.powerCutFired = true;
        _fire(_make(
          vehicle:  vehicle,
          type:     AlertType.powerCut,
          priority: AlertPriority.critical,
          title:    '⚡ Power Cut Detected!',
          message:  '${vehicle.displayName} power dropped from '
                    '${state.lastVoltage.toStringAsFixed(1)} V to '
                    '${voltage.toStringAsFixed(1)} V — possible tampering.',
          speed: speed, lat: lat, lng: lng,
        ));
      } else if (voltage < _lowBatteryVoltage && !state.lowBatteryFired) {
        state.lowBatteryFired = true;
        final priority = voltage < _criticalBattery
            ? AlertPriority.critical
            : AlertPriority.high;
        _fire(_make(
          vehicle:  vehicle,
          type:     AlertType.lowBattery,
          priority: priority,
          title:    '🔋 Low Battery Warning',
          message:  '${vehicle.displayName} battery is at '
                    '${voltage.toStringAsFixed(1)} V — charge soon.',
          speed: speed, lat: lat, lng: lng,
        ));
      }

      // Hysteresis: reset alert flags only once voltage recovers clearly
      if (voltage >= _lowBatteryVoltage + 0.5) {
        state.lowBatteryFired = false;
      }
      // FIX: reset powerCutFired independently of lowBatteryFired
      if (voltage >= state.lastVoltage - 0.5 && state.powerCutFired) {
        state.powerCutFired = false;
      }

      state.lastVoltage = voltage;
    }

    // ── 10. LOW FUEL ──────────────────────────────────────────────────────
    // FIX: AlertType.lowFuel was present in the model but never detected.
    if (fuel >= 0) {
      if (fuel <= _lowFuelPercent && !state.lowFuelFired) {
        state.lowFuelFired = true;
        final priority = fuel <= _criticalFuelPercent
            ? AlertPriority.critical
            : AlertPriority.high;
        _fire(_make(
          vehicle:  vehicle,
          type:     AlertType.lowFuel,
          priority: priority,
          title:    fuel <= _criticalFuelPercent
              ? '⛽ Critical Fuel Level!'
              : '⛽ Low Fuel Warning',
          message:  '${vehicle.displayName} fuel level is at '
                    '${fuel.toStringAsFixed(0)} % — '
                    '${fuel <= _criticalFuelPercent ? "refuel immediately" : "refuel soon"}.',
          speed: speed, lat: lat, lng: lng,
        ));
      }
      // Hysteresis: require 5 % recovery before re-alerting
      if (fuel > _lowFuelPercent + 5) {
        state.lowFuelFired = false;
      }
    }

    // ── 11. MAINTENANCE DUE (odometer-based) ──────────────────────────────
    // FIX: lastOdometer now advances after each alert so the engine
    // re-triggers every _maintenanceOdomKm interval, not just once.
    if (odometer > 0) {
      if (state.lastOdometer == 0) {
        // First ever reading — use it as the baseline without firing
        state.lastOdometer = odometer;
      } else if (odometer - state.lastOdometer >= _maintenanceOdomKm) {
        final driven = odometer - state.lastOdometer;
        _fire(_make(
          vehicle:  vehicle,
          type:     AlertType.maintenanceDue,
          priority: AlertPriority.medium,
          title:    '🔧 Maintenance Due',
          message:  '${vehicle.displayName} has travelled '
                    '${driven.toStringAsFixed(0)} km '
                    'since last service — maintenance required.',
          speed: speed, lat: lat, lng: lng,
        ));
        // Advance baseline so the next interval starts from here
        state.lastOdometer = odometer;
      }
    }

    // ── 12. GEOFENCE CHECK ────────────────────────────────────────────────
    if (hasGps && _geofences.isNotEmpty) {
      _checkGeofences(id, vehicle, lat!, lng!, speed, state);
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // GEOFENCE DETECTION
  // ─────────────────────────────────────────────────────────────────────────
  void _checkGeofences(
    String        vehicleId,
    VehicleModel  vehicle,
    double        lat,
    double        lng,
    double        speed,
    _VehicleState state,
  ) {
    for (final fence in _geofences.values) {
      final distM  = _haversineM(lat, lng, fence.lat, fence.lng);
      final inside = distM <= fence.radiusMeters;

      // FIX: on the very first tick for this fence, seed the map from the
      // actual position instead of blindly assuming "inside = true".
      // This prevents a spurious EXIT alert on the first GPS fix when the
      // vehicle happens to be outside the geofence.
      if (!state.geofenceInsideMap.containsKey(fence.id)) {
        state.geofenceInsideMap[fence.id] = inside;
        continue; // no transition to report on the seed tick
      }

      final wasIn = state.geofenceInsideMap[fence.id]!;

      if (!inside && wasIn && fence.alertOnExit) {
        _fire(_make(
          vehicle:  vehicle,
          type:     AlertType.geofenceExit,
          priority: AlertPriority.high,
          title:    '📍 Geofence Exit — ${fence.name}',
          message:  '${vehicle.displayName} exited the "${fence.name}" zone '
                    '(${distM.toStringAsFixed(0)} m from boundary).',
          speed: speed, lat: lat, lng: lng,
        ));
      } else if (inside && !wasIn && fence.alertOnEnter) {
        _fire(_make(
          vehicle:  vehicle,
          type:     AlertType.geofenceEnter,
          priority: AlertPriority.medium,
          title:    '📍 Geofence Enter — ${fence.name}',
          message:  '${vehicle.displayName} entered the "${fence.name}" zone.',
          speed: speed, lat: lat, lng: lng,
        ));
      }

      state.geofenceInsideMap[fence.id] = inside;
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // PROCESS BACKEND ALERTS (socket newAlert event)
  // ─────────────────────────────────────────────────────────────────────────
  void processBackendAlert(AlertModel alert) {
    _onAlert?.call(alert);
    debugPrint('📡 Backend alert forwarded: ${alert.type.name} — ${alert.title}');
  }

  // ─────────────────────────────────────────────────────────────────────────
  // PERIODIC CHECKS (GPS Lost, etc.)
  // ─────────────────────────────────────────────────────────────────────────
  void _periodicChecks() {
    _checkGpsLost();
  }

  void _checkGpsLost() {
    final now = DateTime.now();
    for (final entry in _states.entries) {
      final state = entry.value;
      if (state.lastGpsUpdate == null) continue;
      if (state.gpsLostFired) continue;

      final elapsed = now.difference(state.lastGpsUpdate!);
      if (elapsed.inMinutes >= _gpsLostMinutes) {
        state.gpsLostFired = true;
        _onAlert?.call(AlertModel(
          id:         '${entry.key}_gpslost_${now.millisecondsSinceEpoch}',
          vehicleId:  entry.key,
          vehicleReg: 'Unknown',
          title:      '📡 GPS Signal Lost',
          message:    'No GPS update from vehicle for '
                      '${elapsed.inMinutes} minutes — possible signal loss.',
          type:       AlertType.gpsLost,
          priority:   AlertPriority.high,
          timestamp:  now,
        ));
        debugPrint('🚨 GPS Lost: vehicle ${entry.key}');
      }
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // FIRE — cooldown-gated alert dispatch
  // ─────────────────────────────────────────────────────────────────────────
  void _fire(AlertModel alert) {
    if (_onAlert == null) return;

    final cooldownKey = '${alert.vehicleId}_${alert.type.name}';
    final cooldown    = _cooldowns[alert.type] ?? const Duration(minutes: 5);
    final lastTime    = _lastFired[cooldownKey];

    if (lastTime != null &&
        DateTime.now().difference(lastTime) < cooldown) {
      debugPrint('🔕 Suppressed (cooldown): ${alert.type.name} '
                 'for ${alert.vehicleId}');
      return;
    }

    _lastFired[cooldownKey] = DateTime.now();
    debugPrint('🚨 Alert FIRED: [${alert.priority.name.toUpperCase()}] '
               '${alert.type.name} — ${alert.message}');
    _onAlert!.call(alert);
  }

  // ─────────────────────────────────────────────────────────────────────────
  // ALERT BUILDER
  // ─────────────────────────────────────────────────────────────────────────
  AlertModel _make({
    required VehicleModel  vehicle,
    required AlertType     type,
    required AlertPriority priority,
    required String        title,
    required String        message,
    double? speed,
    double? lat,
    double? lng,
  }) =>
      AlertModel(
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
        vehicleType: vehicle.type.name,
      );

  // ─────────────────────────────────────────────────────────────────────────
  // CLEANUP
  // ─────────────────────────────────────────────────────────────────────────
  void clearVehicle(String vehicleId) {
    _states.remove(vehicleId);
    _lastFired.removeWhere((k, _) => k.startsWith('${vehicleId}_'));
    debugPrint('🧹 Cleared alert state for vehicle $vehicleId');
  }

  void resetCooldowns(String vehicleId) {
    _lastFired.removeWhere((k, _) => k.startsWith('${vehicleId}_'));
  }

  void resetAllCooldowns() {
    _lastFired.clear();
  }

  // ─────────────────────────────────────────────────────────────────────────
  // HELPERS
  // ─────────────────────────────────────────────────────────────────────────
  static double? _d(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString().trim());
  }

  static bool? _parseBool(dynamic v) {
    if (v == null) return null;
    if (v is bool) return v;
    final s = v.toString().toLowerCase().trim();
    if (s == '1' || s == 'on'  || s == 'true'  || s == 'yes') return true;
    if (s == '0' || s == 'off' || s == 'false' || s == 'no')  return false;
    return null;
  }

  static double _haversineM(
      double lat1, double lng1, double lat2, double lng2) {
    const r    = 6371000.0; // Earth radius in metres
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLng = (lng2 - lng1) * math.pi / 180;
    final a    = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180) *
        math.cos(lat2 * math.pi / 180) *
        math.sin(dLng / 2) * math.sin(dLng / 2);
    return 2 * r * math.asin(math.sqrt(a));
  }
}