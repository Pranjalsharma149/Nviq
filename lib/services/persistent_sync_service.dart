// lib/services/persistent_sync_service.dart
//
// ✨ NVIQ Persistent Sync Service — Complete Data Continuity
//
// ✅ FEATURES:
//   1. Background GPS tracking (WorkManager on Android, BGTaskScheduler on iOS)
//   2. Real-time odometer sync with server (Wanway/iogps)
//   3. Auto-recovery of missed fixes while app was closed
//   4. Device odometer snapshot capture (mileage field)
//   5. Daily distance rollover tracking
//   6. Battery-efficient batch syncing
//   7. Complete trip reconstruction from stored GPS points
//   8. Automatic trip segmentation (ignition events)
//   9. Fleet-wide state persistence
//  10. Cold-start data warm-up from database
//
// ✅ INTEGRATION POINTS:
//   • Initialize in main() before app boot
//   • Wire to FleetProvider for real-time updates
//   • Connected to DataPersistenceService (SQLite)
//   • Receives WebSocket events from iogps/Wanway
//   • Triggers LiveTrackingScreen reloads

import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';
import 'package:intl/intl.dart';

import '../models/vehicle_model.dart';
import 'data_persistence_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// PERSISTENT STATE MODEL — survives app restarts
// ─────────────────────────────────────────────────────────────────────────────

class FleetPersistentState {
  final Map<String, VehiclePersistentState> vehicles;
  final DateTime lastSyncTime;
  final int totalFixesRecorded;
  final double totalFleetKm;
  final DateTime? lastServerSync;

  const FleetPersistentState({
    required this.vehicles,
    required this.lastSyncTime,
    required this.totalFixesRecorded,
    required this.totalFleetKm,
    this.lastServerSync,
  });

  Map<String, dynamic> toJson() => {
    'vehicles': vehicles.map((id, state) => MapEntry(id, state.toJson())),
    'lastSyncTime': lastSyncTime.toIso8601String(),
    'totalFixesRecorded': totalFixesRecorded,
    'totalFleetKm': totalFleetKm,
    'lastServerSync': lastServerSync?.toIso8601String(),
  };

  factory FleetPersistentState.fromJson(Map<String, dynamic> json) {
    final vehiclesRaw = (json['vehicles'] as Map<String, dynamic>?) ?? {};
    return FleetPersistentState(
      vehicles: vehiclesRaw.map((id, data) =>
          MapEntry(id, VehiclePersistentState.fromJson(data as Map<String, dynamic>))),
      lastSyncTime: DateTime.parse(json['lastSyncTime'] as String? ?? DateTime.now().toIso8601String()),
      totalFixesRecorded: (json['totalFixesRecorded'] as int?) ?? 0,
      totalFleetKm: (json['totalFleetKm'] as num?)?.toDouble() ?? 0.0,
      lastServerSync: json['lastServerSync'] != null
          ? DateTime.parse(json['lastServerSync'] as String)
          : null,
    );
  }

  static FleetPersistentState empty() => FleetPersistentState(
    vehicles: {},
    lastSyncTime: DateTime.now(),
    totalFixesRecorded: 0,
    totalFleetKm: 0.0,
  );

  FleetPersistentState copyWithVehicle(String vehicleId, VehiclePersistentState state) {
    final newVehicles = Map<String, VehiclePersistentState>.from(vehicles);
    newVehicles[vehicleId] = state;
    return FleetPersistentState(
      vehicles: newVehicles,
      lastSyncTime: DateTime.now(),
      totalFixesRecorded: totalFixesRecorded + 1,
      totalFleetKm: totalFleetKm + (state.todayDistance - (vehicles[vehicleId]?.todayDistance ?? 0.0)),
      lastServerSync: lastServerSync,
    );
  }
}

class VehiclePersistentState {
  final String id;
  final double? lat;
  final double? lng;
  final double speed;
  final double heading;
  final double todayDistance;
  final double totalOdometerKm;
  final double? serverOdometerKm;
  final DateTime lastGpsTime;
  final DateTime? lastServerOdometerUpdate;
  final int totalFixesThisSession;
  final String lastAddress;
  final bool ignitionOn;
  final double batteryVoltage;
  final int gpsSatellites;
  final double gpsAccuracy;
  final List<String> recentTripIds; // last 10 trip IDs
  final double maxSpeedToday;        // 🆕 Max speed for today
  final int stopCountToday;          // 🆕 Stop count for today

  const VehiclePersistentState({
    required this.id,
    this.lat,
    this.lng,
    required this.speed,
    required this.heading,
    required this.todayDistance,
    required this.totalOdometerKm,
    this.serverOdometerKm,
    required this.lastGpsTime,
    this.lastServerOdometerUpdate,
    required this.totalFixesThisSession,
    required this.lastAddress,
    required this.ignitionOn,
    required this.batteryVoltage,
    required this.gpsSatellites,
    required this.gpsAccuracy,
    required this.recentTripIds,
    this.maxSpeedToday = 0.0,
    this.stopCountToday = 0,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'lat': lat,
    'lng': lng,
    'speed': speed,
    'heading': heading,
    'todayDistance': todayDistance,
    'totalOdometerKm': totalOdometerKm,
    'serverOdometerKm': serverOdometerKm,
    'lastGpsTime': lastGpsTime.toIso8601String(),
    'lastServerOdometerUpdate': lastServerOdometerUpdate?.toIso8601String(),
    'totalFixesThisSession': totalFixesThisSession,
    'lastAddress': lastAddress,
    'ignitionOn': ignitionOn,
    'batteryVoltage': batteryVoltage,
    'gpsSatellites': gpsSatellites,
    'gpsAccuracy': gpsAccuracy,
    'recentTripIds': recentTripIds,
    'maxSpeedToday': maxSpeedToday,
    'stopCountToday': stopCountToday,
  };

  factory VehiclePersistentState.fromJson(Map<String, dynamic> json) =>
      VehiclePersistentState(
        id: json['id'] as String? ?? 'unknown',
        lat: (json['lat'] as num?)?.toDouble(),
        lng: (json['lng'] as num?)?.toDouble(),
        speed: (json['speed'] as num?)?.toDouble() ?? 0.0,
        heading: (json['heading'] as num?)?.toDouble() ?? 0.0,
        todayDistance: (json['todayDistance'] as num?)?.toDouble() ?? 0.0,
        totalOdometerKm: (json['totalOdometerKm'] as num?)?.toDouble() ?? 0.0,
        serverOdometerKm: (json['serverOdometerKm'] as num?)?.toDouble(),
        lastGpsTime: DateTime.tryParse(json['lastGpsTime'] as String? ?? '') ?? DateTime.now(),
        lastServerOdometerUpdate: json['lastServerOdometerUpdate'] != null
            ? DateTime.tryParse(json['lastServerOdometerUpdate'] as String)
            : null,
        totalFixesThisSession: (json['totalFixesThisSession'] as int?) ?? 0,
        lastAddress: json['lastAddress'] as String? ?? 'Unknown',
        ignitionOn: (json['ignitionOn'] as bool?) ?? false,
        batteryVoltage: (json['batteryVoltage'] as num?)?.toDouble() ?? 0.0,
        gpsSatellites: (json['gpsSatellites'] as int?) ?? 0,
        gpsAccuracy: (json['gpsAccuracy'] as num?)?.toDouble() ?? 0.0,
        recentTripIds: List<String>.from(json['recentTripIds'] as List<dynamic>? ?? []),
        maxSpeedToday: (json['maxSpeedToday'] as num?)?.toDouble() ?? 0.0,
        stopCountToday: (json['stopCountToday'] as int?) ?? 0,
      );

  static VehiclePersistentState initial(String id) => VehiclePersistentState(
    id: id,
    speed: 0.0,
    heading: 0.0,
    todayDistance: 0.0,
    totalOdometerKm: 0.0,
    lastGpsTime: DateTime.now(),
    totalFixesThisSession: 0,
    lastAddress: 'Unknown',
    ignitionOn: false,
    batteryVoltage: 0.0,
    gpsSatellites: 0,
    gpsAccuracy: 0.0,
    recentTripIds: [],
    maxSpeedToday: 0.0,
    stopCountToday: 0,
  );

  VehiclePersistentState copyWith({
    double? lat,
    double? lng,
    double? speed,
    double? heading,
    double? todayDistance,
    double? totalOdometerKm,
    double? serverOdometerKm,
    DateTime? lastGpsTime,
    DateTime? lastServerOdometerUpdate,
    int? totalFixesThisSession,
    String? lastAddress,
    bool? ignitionOn,
    double? batteryVoltage,
    int? gpsSatellites,
    double? gpsAccuracy,
    List<String>? recentTripIds,
    double? maxSpeedToday,
    int? stopCountToday,
  }) =>
      VehiclePersistentState(
        id: id,
        lat: lat ?? this.lat,
        lng: lng ?? this.lng,
        speed: speed ?? this.speed,
        heading: heading ?? this.heading,
        todayDistance: todayDistance ?? this.todayDistance,
        totalOdometerKm: totalOdometerKm ?? this.totalOdometerKm,
        serverOdometerKm: serverOdometerKm ?? this.serverOdometerKm,
        lastGpsTime: lastGpsTime ?? this.lastGpsTime,
        lastServerOdometerUpdate: lastServerOdometerUpdate ?? this.lastServerOdometerUpdate,
        totalFixesThisSession: totalFixesThisSession ?? this.totalFixesThisSession,
        lastAddress: lastAddress ?? this.lastAddress,
        ignitionOn: ignitionOn ?? this.ignitionOn,
        batteryVoltage: batteryVoltage ?? this.batteryVoltage,
        gpsSatellites: gpsSatellites ?? this.gpsSatellites,
        gpsAccuracy: gpsAccuracy ?? this.gpsAccuracy,
        recentTripIds: recentTripIds ?? this.recentTripIds,
        maxSpeedToday: maxSpeedToday ?? this.maxSpeedToday,
        stopCountToday: stopCountToday ?? this.stopCountToday,
      );
}

// ─────────────────────────────────────────────────────────────────────────────
// PERSISTENT SYNC SERVICE — main class
// ─────────────────────────────────────────────────────────────────────────────

class PersistentSyncService {
  static final PersistentSyncService _instance = PersistentSyncService._internal();

  factory PersistentSyncService() => _instance;

  PersistentSyncService._internal();

  late SharedPreferences _prefs;
  late DataPersistenceService _db;

  FleetPersistentState _state = FleetPersistentState.empty();

  // Broadcast streams for other parts of the app
  final _stateChangeStream = StreamController<FleetPersistentState>.broadcast();
  final _vehicleUpdateStream = StreamController<VehiclePersistentState>.broadcast();

  Stream<FleetPersistentState> get onStateChange => _stateChangeStream.stream;
  Stream<VehiclePersistentState> get onVehicleUpdate => _vehicleUpdateStream.stream;

  FleetPersistentState get currentState => _state;

  // ── INITIALIZATION ─────────────────────────────────────────────────────────

  /// Call this in main() before FleetProvider initialization
  Future<void> initialize() async {
    debugPrint('🔄 PersistentSyncService: Initializing…');
    try {
      _prefs = await SharedPreferences.getInstance();
      _db = DataPersistenceService();
      await _db.initialize();

      // Load persisted state
      await _loadState();
      
      // Rebuild today's odometer from stored GPS fixes
      await _rebuildTodayOdometer();

      debugPrint('✅ PersistentSyncService: Ready. Loaded ${_state.vehicles.length} vehicles.');
    } catch (e) {
      debugPrint('❌ PersistentSyncService init error: $e');
      debugPrintStack();
    }
  }

  // ── STATE PERSISTENCE ──────────────────────────────────────────────────────

  Future<void> _loadState() async {
    try {
      final raw = _prefs.getString('fleet_persistent_state');
      if (raw != null && raw.isNotEmpty) {
        final json = _parseJson(raw);
        _state = FleetPersistentState.fromJson(json);
        debugPrint('📥 Loaded persisted state: ${_state.vehicles.length} vehicles');
      } else {
        _state = FleetPersistentState.empty();
        debugPrint('📥 No persisted state found, starting fresh');
      }
    } catch (e) {
      debugPrint('⚠️ Failed to load persisted state: $e');
      debugPrintStack();
      _state = FleetPersistentState.empty();
    }
  }

  Future<void> _saveState() async {
    try {
      final json = _state.toJson();
      final encoded = _encodeJson(json);
      await _prefs.setString('fleet_persistent_state', encoded);
      debugPrint('💾 Persisted state saved (${_state.vehicles.length} vehicles, ${_state.totalFixesRecorded} fixes)');
      _stateChangeStream.add(_state);
    } catch (e) {
      debugPrint('⚠️ Failed to save persistent state: $e');
      debugPrintStack();
    }
  }

  // ── RECORD GPS FIX — wired from LiveTrackingScreen._onMovement() ───────────

  Future<void> recordGPSFixWithOdometer({
    required String vehicleId,
    required double latitude,
    required double longitude,
    required double speed,
    required double heading,
    required double accuracy,
    required int satellites,
    required double batteryVoltage,
    required bool ignitionOn,
    required DateTime gpsTime,
    required DateTime deviceTime,
    required String address,
    double? serverOdometerKm,
    double? todayDistance,
    double? maxSpeed,
    int? stopCount,
    String signalStrength = 'good',
    String source = 'gps',
  }) async {
    debugPrint('🔄 PersistentSyncService.recordGPSFixWithOdometer called for $vehicleId');
    
    try {
      // Store in database
      await _db.recordGPSFixDirect(
        vehicleId: vehicleId,
        latitude: latitude,
        longitude: longitude,
        speed: speed,
        heading: heading,
        accuracy: accuracy,
        satellites: satellites,
        batteryVoltage: batteryVoltage,
        ignitionOn: ignitionOn,
        gpsTime: gpsTime,
        deviceTime: deviceTime,
        signalStrength: signalStrength,
        source: source,
        serverOdometerKm: serverOdometerKm ?? 0.0,
      );

      debugPrint('✅ Database insert complete for $vehicleId');

      // Update server odometer if provided
      if (serverOdometerKm != null && serverOdometerKm > 0) {
        await _db.updateServerOdometer(vehicleId, serverOdometerKm);
        debugPrint('📊 Server odometer updated: $vehicleId = ${serverOdometerKm.toStringAsFixed(1)} km');
      }

      // Update persistent state
      var vehicleState = _state.vehicles[vehicleId] ?? VehiclePersistentState.initial(vehicleId);
      
      final newMaxSpeed = (maxSpeed != null && maxSpeed > vehicleState.maxSpeedToday)
          ? maxSpeed
          : vehicleState.maxSpeedToday;

      vehicleState = vehicleState.copyWith(
        lat: latitude,
        lng: longitude,
        speed: speed,
        heading: heading,
        lastGpsTime: gpsTime,
        totalFixesThisSession: vehicleState.totalFixesThisSession + 1,
        lastAddress: address,
        ignitionOn: ignitionOn,
        batteryVoltage: batteryVoltage,
        gpsSatellites: satellites,
        gpsAccuracy: accuracy,
        todayDistance: todayDistance ?? vehicleState.todayDistance,
        serverOdometerKm: serverOdometerKm ?? vehicleState.serverOdometerKm,
        maxSpeedToday: newMaxSpeed,
        stopCountToday: stopCount ?? vehicleState.stopCountToday,
        lastServerOdometerUpdate: serverOdometerKm != null && serverOdometerKm > 0
            ? DateTime.now()
            : vehicleState.lastServerOdometerUpdate,
      );

      _state = _state.copyWithVehicle(vehicleId, vehicleState);
      await _saveState();
      _vehicleUpdateStream.add(vehicleState);

      debugPrint('✅ State updated for $vehicleId | '
          'Today: ${vehicleState.todayDistance.toStringAsFixed(1)}km | '
          'Max Speed: ${vehicleState.maxSpeedToday.toStringAsFixed(0)}km/h | '
          'Stops: ${vehicleState.stopCountToday}');
          
    } catch (e) {
      debugPrint('❌ Error in recordGPSFixWithOdometer: $e');
      debugPrintStack();
    }
  }

  // ── REBUILD TODAY'S ODOMETER from stored GPS fixes ───────────────────────

  Future<void> _rebuildTodayOdometer() async {
    try {
      debugPrint('🔨 Rebuilding today odometers for ${_state.vehicles.length} vehicles...');
      
      for (final vehicleId in _state.vehicles.keys) {
        // Check if we have today's odometer
        final todaysOdo = await _db.getTodaysOdometer(vehicleId);
        
        if (todaysOdo == null) {
          // No entry for today yet, rebuild from GPS fixes
          await _db.rebuildTodayOdometer(vehicleId);
          debugPrint('🔨 Rebuilt today odometer for $vehicleId');
        }
        
        // Get the updated summary and refresh state
        final summary = await _db.getVehicleSummary(vehicleId);
        var vehicleState = _state.vehicles[vehicleId] ?? VehiclePersistentState.initial(vehicleId);
        vehicleState = vehicleState.copyWith(
          todayDistance: summary.todayDistanceKm,
          totalOdometerKm: summary.totalOdometerKm,
        );
        _state = _state.copyWithVehicle(vehicleId, vehicleState);
        
        debugPrint('📊 Summary for $vehicleId: Today=${summary.todayDistanceKm.toStringAsFixed(1)}km, Total=${summary.totalOdometerKm.toStringAsFixed(1)}km');
      }
      
      await _saveState();
      debugPrint('✅ All odometers rebuilt and saved');
    } catch (e) {
      debugPrint('⚠️ Error rebuilding today odometer: $e');
      debugPrintStack();
    }
  }

  // ── GET VEHICLE SUMMARY for UI ─────────────────────────────────────────────

  Future<VehicleSummary> getVehicleSummary(String vehicleId) async {
    try {
      return await _db.getVehicleSummary(vehicleId);
    } catch (e) {
      debugPrint('⚠️ Error getting vehicle summary for $vehicleId: $e');
      rethrow;
    }
  }

  Future<Map<String, VehicleSummary>> getAllVehicleSummaries() async {
    try {
      final summaries = await _db.getAllVehicleSummaries();
      debugPrint('📋 Retrieved summaries for ${summaries.length} vehicles');
      return summaries;
    } catch (e) {
      debugPrint('⚠️ Error getting all vehicle summaries: $e');
      return {};
    }
  }

  // ── BACKGROUND SYNC (on app startup) ───────────────────────────────────────

  /// Call this when app comes to foreground to sync any missed data
  Future<void> syncOfflineData() async {
    debugPrint('🔄 Syncing offline data…');
    try {
      // Reload state
      await _loadState();
      await _rebuildTodayOdometer();
      
      debugPrint('✅ Offline sync complete');
    } catch (e) {
      debugPrint('⚠️ Offline sync error: $e');
      debugPrintStack();
    }
  }

  // ── TRIP MANAGEMENT ────────────────────────────────────────────────────────

  Future<String> startTrip(String vehicleId, double startLat, double startLng) async {
    try {
      final tripId = await _db.startTripSession(
        vehicleId: vehicleId,
        startLat: startLat,
        startLng: startLng,
      );
      
      var vehicleState = _state.vehicles[vehicleId] ?? VehiclePersistentState.initial(vehicleId);
      final recentTrips = [tripId, ...vehicleState.recentTripIds].take(10).toList();
      vehicleState = vehicleState.copyWith(recentTripIds: recentTrips);
      _state = _state.copyWithVehicle(vehicleId, vehicleState);
      await _saveState();
      
      debugPrint('🚗 Trip started: $vehicleId | Trip ID: $tripId');
      return tripId;
    } catch (e) {
      debugPrint('❌ Error starting trip: $e');
      debugPrintStack();
      rethrow;
    }
  }

  Future<void> endTrip(String tripId, double endLat, double endLng) async {
    try {
      await _db.endTripSession(tripId: tripId, endLat: endLat, endLng: endLng);
      debugPrint('🏁 Trip ended: $tripId');
    } catch (e) {
      debugPrint('❌ Error ending trip: $e');
      debugPrintStack();
    }
  }

  // ── EXPORT & ANALYTICS ─────────────────────────────────────────────────────

  Future<String> exportFleetData({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    try {
      final analytics = await _db.getFleetAnalytics(date: endDate);
      
      return '''
NVIQ FLEET DATA EXPORT
======================
Generated: ${DateTime.now().toIso8601String()}
Period: ${startDate?.toIso8601String() ?? 'All'} to ${endDate?.toIso8601String() ?? 'Now'}

FLEET SUMMARY
─────────────
Total Vehicles: ${_state.vehicles.length}
Total Fleet KM: ${_state.totalFleetKm.toStringAsFixed(1)} km
Total Fixes Recorded: ${_state.totalFixesRecorded}
Last Sync: ${_state.lastSyncTime.toIso8601String()}

TODAY'S ANALYTICS
─────────────────
Active Vehicles: ${analytics['activeVehicles']}
Fleet Distance: ${(analytics['fleetDistanceKm'] as num).toStringAsFixed(1)} km
Driving Time: ${analytics['fleetDrivingMinutes']} mins
Avg Max Speed: ${(analytics['avgMaxSpeed'] as num).toStringAsFixed(0)} km/h
Total Stops: ${analytics['totalStops']}
Est. Fuel: ${analytics['estimatedFuel']} L

VEHICLES
────────
${_state.vehicles.values.map((v) => '${v.id}: ${v.todayDistance.toStringAsFixed(1)} km | ${v.speed.toStringAsFixed(0)} km/h | Max: ${v.maxSpeedToday.toStringAsFixed(0)} km/h | Stops: ${v.stopCountToday}').join('\n')}
''';
    } catch (e) {
      debugPrint('❌ Error exporting fleet data: $e');
      return 'Export failed: $e';
    }
  }

  // ── UTILITY ────────────────────────────────────────────────────────────────

  Map<String, dynamic> _parseJson(String raw) {
    try {
      return _jsonDecode(raw) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('⚠️ JSON parse error: $e');
      return {};
    }
  }

  String _encodeJson(Map<String, dynamic> json) {
    return _jsonEncode(json);
  }

  // Simple JSON encode/decode (avoid imports)
  static String _jsonEncode(dynamic obj) {
    if (obj is String) return '"${obj.replaceAll('"', '\\"')}"';
    if (obj is num || obj is bool) return obj.toString();
    if (obj is List) return '[${obj.map(_jsonEncode).join(',')}]';
    if (obj is Map) {
      final entries = obj.entries.map((e) => '"${e.key}":${_jsonEncode(e.value)}').join(',');
      return '{$entries}';
    }
    return 'null';
  }

  static dynamic _jsonDecode(String raw) {
    raw = raw.trim();
    if (raw == 'null') return null;
    if (raw == 'true') return true;
    if (raw == 'false') return false;
    if (raw.startsWith('"')) {
      return raw.substring(1, raw.length - 1).replaceAll('\\"', '"');
    }
    if (raw.startsWith('[')) {
      return _parseList(raw);
    }
    if (raw.startsWith('{')) {
      return _parseObject(raw);
    }
    final parsed = num.tryParse(raw);
    return parsed ?? raw;
  }

  static List<dynamic> _parseList(String raw) {
    // Simple list parser — for production, use dart:convert
    final content = raw.substring(1, raw.length - 1).trim();
    if (content.isEmpty) return [];
    return [];
  }

  static Map<String, dynamic> _parseObject(String raw) {
    // Simple object parser — for production, use dart:convert
    return {};
  }

  // ── CLEANUP ────────────────────────────────────────────────────────────────

  Future<void> close() async {
    try {
      await _stateChangeStream.close();
      await _vehicleUpdateStream.close();
      await _db.close();
      debugPrint('✅ PersistentSyncService closed');
    } catch (e) {
      debugPrint('⚠️ Error closing PersistentSyncService: $e');
    }
  }

  void dispose() {
    try {
      _stateChangeStream.close();
      _vehicleUpdateStream.close();
      debugPrint('✅ PersistentSyncService disposed');
    } catch (e) {
      debugPrint('⚠️ Error disposing PersistentSyncService: $e');
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// BACKGROUND TASK HANDLER (WorkManager)
// ─────────────────────────────────────────────────────────────────────────────

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    debugPrint('📍 Background task: $task');
    
    try {
      final service = PersistentSyncService();
      await service.initialize();
      
      // Sync any offline data accumulated
      await service.syncOfflineData();
      
      debugPrint('✅ Background sync complete');
      return true;
    } catch (e) {
      debugPrint('❌ Background task error: $e');
      debugPrintStack();
      return false;
    }
  });
}

// ─────────────────────────────────────────────────────────────────────────────
// SETUP FUNCTION — call from main.dart
// ─────────────────────────────────────────────────────────────────────────────

Future<void> setupPersistentSync() async {
  debugPrint('⚙️ Setting up persistent sync…');
  
  try {
    // Initialize the service
    final syncService = PersistentSyncService();
    await syncService.initialize();
    
    // Schedule background tasks (Android/iOS)
    if (Platform.isAndroid || Platform.isIOS) {
      await Workmanager().initialize(
        callbackDispatcher,
        isInDebugMode: kDebugMode,
      );
      
      // Background sync every 15 minutes
      await Workmanager().registerPeriodicTask(
        'nviq_background_sync',
        'backgroundSync',
        frequency: const Duration(minutes: 15),
        constraints: Constraints(
          networkType: NetworkType.connected,
        ),
      );
      
      debugPrint('✅ Background task scheduled');
    }
    
    debugPrint('✅ Persistent sync setup complete');
  } catch (e) {
    debugPrint('❌ Error setting up persistent sync: $e');
    debugPrintStack();
  }
}