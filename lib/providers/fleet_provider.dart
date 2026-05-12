// lib/providers/fleet_provider.dart
// =============================================================================
// NVIQ Fleet Provider — Complete GPS Tracking System with Real-Time Alert Engine
// v5.2 — FIXED: fetchTripHistory now calls ApiService backend (real GPS logs)
//
// CHANGES vs v5.1:
//   ✅ FIX 7: fetchTripHistory() now calls ApiService().fetchTripHistory() first
//             Falls back to local SharedPreferences trips only if API returns null/empty
//             Real GPS route points from /api/trips/history are now used by
//             TripHistoryScreen's _JourneyDataService for GPS journey detection
// =============================================================================

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/vehicle_model.dart';
import '../models/alert_model.dart';
import '../models/geofence_model.dart';
import '../models/command_model.dart';
// NOTE: api_service.dart is imported but we only use its ApiService class.
// DailyAnalytics comes exclusively from vehicle_model.dart.
import '../services/api_service.dart' show ApiService;
import '../services/socket_service.dart';
import '../services/alert_engine_service.dart';
import '../services/geofence_service.dart';
import '../services/command_service.dart';
import '../screens/trip_history_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// TOP-LEVEL HELPER — callable from any screen without importing provider state
// ─────────────────────────────────────────────────────────────────────────────

Future<bool> isNviqProfileComplete() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('nviq_user_profile_v2');
    if (raw == null || raw.isEmpty) return false;
    final data = Map<String, dynamic>.from(jsonDecode(raw));
    final name = (data['name'] as String?)?.trim() ?? '';
    return name.isNotEmpty;
  } catch (_) {
    return false;
  }
}

Future<String> getNviqUserId() async {
  final prefs = await SharedPreferences.getInstance();
  String? id = prefs.getString('nviq_user_id');
  if (id == null || id.isEmpty) {
    final ts = DateTime.now().millisecondsSinceEpoch % 100000;
    id = 'NV${ts.toString().padLeft(5, '0')}';
    await prefs.setString('nviq_user_id', id);
  }
  return id;
}

// ─────────────────────────────────────────────────────────────────────────────
// Alert Filter State
// ─────────────────────────────────────────────────────────────────────────────
class AlertFilterState {
  final AlertPriority? priority;
  final AlertType?     type;
  final String?        vehicleId;
  final String         searchQuery;
  final bool           unreadOnly;

  const AlertFilterState({
    this.priority,
    this.type,
    this.vehicleId,
    this.searchQuery = '',
    this.unreadOnly  = false,
  });

  AlertFilterState copyWith({
    AlertPriority? priority,
    AlertType?     type,
    String?        vehicleId,
    String?        searchQuery,
    bool?          unreadOnly,
    bool           clearPriority = false,
    bool           clearType     = false,
    bool           clearVehicle  = false,
  }) =>
      AlertFilterState(
        priority:    clearPriority ? null : (priority    ?? this.priority),
        type:        clearType     ? null : (type        ?? this.type),
        vehicleId:   clearVehicle  ? null : (vehicleId   ?? this.vehicleId),
        searchQuery: searchQuery ?? this.searchQuery,
        unreadOnly:  unreadOnly  ?? this.unreadOnly,
      );

  bool get hasActiveFilters =>
      priority != null ||
      type != null ||
      vehicleId != null ||
      searchQuery.isNotEmpty ||
      unreadOnly;
}

// ─────────────────────────────────────────────────────────────────────────────
// Alert Statistics
// ─────────────────────────────────────────────────────────────────────────────
class AlertStatistics {
  final int total;
  final int unread;
  final int acknowledged;
  final int critical;
  final int high;
  final int medium;
  final int low;
  final Map<AlertType, int> byType;
  final Map<String, int>    byVehicle;
  final DateTime?           lastAlertTime;

  const AlertStatistics({
    this.total         = 0,
    this.unread        = 0,
    this.acknowledged  = 0,
    this.critical      = 0,
    this.high          = 0,
    this.medium        = 0,
    this.low           = 0,
    this.byType        = const {},
    this.byVehicle     = const {},
    this.lastAlertTime,
  });
}

// ─────────────────────────────────────────────────────────────────────────────
// Real-Time Alert Throttle
// ─────────────────────────────────────────────────────────────────────────────
class _AlertThrottle {
  final _lastFired = <String, DateTime>{};
  final Duration window;

  _AlertThrottle({this.window = const Duration(minutes: 2)});

  bool isSuppressed(String vehicleId, AlertType type) {
    final key  = '${vehicleId}_${type.name}';
    final last = _lastFired[key];
    if (last == null) return false;
    return DateTime.now().difference(last) < window;
  }

  void record(String vehicleId, AlertType type) {
    _lastFired['${vehicleId}_${type.name}'] = DateTime.now();
  }

  void clearVehicle(String vehicleId) {
    _lastFired.removeWhere((k, _) => k.startsWith('${vehicleId}_'));
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Speed Threshold Config
// ─────────────────────────────────────────────────────────────────────────────
class SpeedThresholds {
  final double overspeedKmh;
  final double extremeOverspeedKmh;

  const SpeedThresholds({
    this.overspeedKmh        = 80.0,
    this.extremeOverspeedKmh = 120.0,
  });
}

// ─────────────────────────────────────────────────────────────────────────────
// FleetProvider
// ─────────────────────────────────────────────────────────────────────────────
class FleetProvider extends ChangeNotifier {

  // ── SharedPrefs key constants ──────────────────────────────────────────────
  static const String _kVehiclesPrefix = 'nviq_vehicles_';
  static const String _kNviqIdKey      = 'nviq_user_id';

  // ── Current user scope ─────────────────────────────────────────────────────
  String _currentNviqId = '';
  String get currentNviqId => _currentNviqId;
  String get _vehiclesKey => '$_kVehiclesPrefix$_currentNviqId';

  // ── Storage ────────────────────────────────────────────────────────────────
  final LinkedHashMap<String, VehicleModel>  _vehicles  = LinkedHashMap();
  final LinkedHashMap<String, AlertModel>    _alerts    = LinkedHashMap();
  final Map<String, GeofenceModel>           _geofences = {};
  final Map<String, CommandModel>            _commands  = {};

  // ── FIX A + FIX B: Daily analytics — typed with vehicle_model.dart's DailyAnalytics
  final Map<String, DailyAnalytics> _dailyAnalytics = <String, DailyAnalytics>{};

  Map<String, DailyAnalytics> get dailyAnalytics =>
      Map<String, DailyAnalytics>.unmodifiable(_dailyAnalytics);

  DailyAnalytics? analyticsFor(String vehicleId) => _dailyAnalytics[vehicleId];

  // Analytics refresh timer — every 5 minutes
  static const int _kAnalyticsRefreshMs = 5 * 60 * 1000;
  Timer? _analyticsTimer;
  bool   _analyticsLoading = false;
  DateTime? _lastAnalyticsDate;

  // ── Alert engine state ─────────────────────────────────────────────────────
  final _AlertThrottle    _throttle        = _AlertThrottle();
  final SpeedThresholds   _speedThresholds = const SpeedThresholds();
  AlertFilterState        _filterState     = const AlertFilterState();
  AlertStatistics         _statistics      = const AlertStatistics();

  // ── Idling detection ───────────────────────────────────────────────────────
  final Map<String, DateTime> _idleStartTimes = {};
  final Map<String, double>   _lastSpeed      = {};
  static const Duration       _idleThreshold  = Duration(minutes: 3);

  // ── Geofence in/out state ──────────────────────────────────────────────────
  final Map<String, bool> _insideGeofence = {};

  // ── UI & loading state ─────────────────────────────────────────────────────
  bool    _loading         = false;
  bool    _alertsLoading   = false;
  String? _error;
  String? _alertError;
  bool    _socketConnected = false;
  Timer?  _refreshTimer;
  Timer?  _alertStatsTimer;
  String? _selectedVehicleId;

  // ── External services ──────────────────────────────────────────────────────
  final AlertService    _alertEngine     = AlertService();
  final GeofenceService _geofenceService = GeofenceService();
  final CommandService  _commandService  = CommandService();

  // ── Live tracking callback ─────────────────────────────────────────────────
  void Function(Map<String, dynamic>)? _liveTrackingHandler;

  // ══════════════════════════════════════════════════════════════════════════
  // GETTERS — VEHICLES
  // ══════════════════════════════════════════════════════════════════════════
  List<VehicleModel> get vehicles      => _vehicles.values.toList();
  int                get totalVehicles => _vehicles.length;

  int get onlineVehicles  => _vehicles.values.where((v) => v.isOnline).length;
  int get offlineVehicles => _vehicles.values.where((v) => !v.isOnline).length;
  int get liveVehicles    => _vehicles.values.where((v) => v.isLive).length;
  int get movingVehicles  =>
      _vehicles.values.where((v) => v.status == VehicleStatus.moving).length;
  int get idleVehicles    =>
      _vehicles.values.where((v) => v.status == VehicleStatus.idle).length;

  List<VehicleModel> get longOfflineVehicles => _vehicles.values
      .where((v) =>
          !v.isOnline &&
          v.lastOnlineAt != null &&
          DateTime.now().difference(v.lastOnlineAt!).inHours >= 1)
      .toList();

  VehicleModel? get selectedVehicle =>
      _selectedVehicleId != null ? _vehicles[_selectedVehicleId] : null;

  double get avgSpeed {
    final moving = _vehicles.values.where((v) => v.speed > 0).toList();
    if (moving.isEmpty) return 0;
    return moving.fold(0.0, (s, v) => s + v.speed) / moving.length;
  }

  int    get totalTrips    => movingVehicles;
  double get totalDistance =>
      _vehicles.values.where((v) => v.speed > 5).fold(0.0, (s, _) => s + 12.0);

  // ── Aggregate analytics getters ────────────────────────────────────────────
  double get fleetTodayDistanceKm =>
      _dailyAnalytics.values.fold<double>(
          0.0, (double sum, DailyAnalytics a) => sum + a.totalDistanceKm);

  double get fleetTodayEngineHours =>
      _dailyAnalytics.values.fold<double>(
          0.0, (double sum, DailyAnalytics a) => sum + a.engineHours);

  double get fleetTodayIdleHours =>
      _dailyAnalytics.values.fold<double>(
          0.0, (double sum, DailyAnalytics a) => sum + a.idleHours);

  int get fleetTodayTrips =>
      _dailyAnalytics.values.fold<int>(
          0, (int sum, DailyAnalytics a) => sum + a.tripCount);

  // ══════════════════════════════════════════════════════════════════════════
  // GETTERS — GEOFENCES
  // ══════════════════════════════════════════════════════════════════════════
  List<GeofenceModel> get geofences {
    final fromService = _geofenceService.getGeofencesForVehicle('all');
    final serviceIds  = fromService.map((g) => g.id).toSet();
    final localOnly   = _geofences.values
        .where((g) => !serviceIds.contains(g.id))
        .toList();
    return [...fromService, ...localOnly];
  }

  // ══════════════════════════════════════════════════════════════════════════
  // GETTERS — ALERTS
  // ══════════════════════════════════════════════════════════════════════════
  bool             get alertsLoading      => _alertsLoading;
  String?          get alertError         => _alertError;
  int              get totalAlertCount    => _alerts.length;
  int              get alertCount         => totalAlertCount;
  AlertStatistics  get alertStatistics    => _statistics;
  AlertFilterState get filterState        => _filterState;
  bool             get hasActiveFilters   => _filterState.hasActiveFilters;

  int get unreadAlertCount =>
      _alerts.values.where((a) => !a.isRead).length;
  int get criticalAlertCount =>
      _alerts.values
          .where((a) => a.priority == AlertPriority.critical && !a.isRead)
          .length;
  int get criticalUnreadCount => criticalAlertCount;

  bool    get isSocketConnected => _socketConnected;
  bool    get isLoading         => _loading;
  String? get error             => _error;

  List<AlertModel> get alerts =>
      _alerts.values.toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

  List<AlertModel> get filteredAlerts => _applyFilters(_alerts.values.toList());

  List<AlertModel> alertsByPriority(AlertPriority? priority) {
    var list = priority == null
        ? _alerts.values.toList()
        : _alerts.values.where((a) => a.priority == priority).toList();

    if (_filterState.searchQuery.isNotEmpty) {
      final q = _filterState.searchQuery.toLowerCase();
      list = list
          .where((a) =>
              a.title.toLowerCase().contains(q) ||
              a.message.toLowerCase().contains(q) ||
              a.vehicleReg.toLowerCase().contains(q) ||
              a.displayVehicle.toLowerCase().contains(q) ||
              (a.pocName?.toLowerCase().contains(q) ?? false))
          .toList();
    }

    return list..sort((a, b) => b.timestamp.compareTo(a.timestamp));
  }

  Map<AlertPriority, int> get alertCountsByPriority => {
    for (final p in AlertPriority.values)
      p: _alerts.values.where((a) => a.priority == p).length,
  };

  List<AlertModel> get recentAlerts {
    final cutoff = DateTime.now().subtract(const Duration(hours: 24));
    return _alerts.values
        .where((a) => a.timestamp.isAfter(cutoff))
        .toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
  }

  List<AlertModel> get unreadAlerts =>
      _alerts.values.where((a) => !a.isRead).toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

  List<AlertModel> alertsForVehicle(String vehicleId) =>
      _alerts.values
          .where((a) => a.vehicleId == vehicleId)
          .toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

  bool get analyticsLoading => _analyticsLoading;

  // ══════════════════════════════════════════════════════════════════════════
  // INIT
  // ══════════════════════════════════════════════════════════════════════════
  FleetProvider() {
    _init();
  }

  Future<void> _init() async {
    _loading = true;
    notifyListeners();
    try {
      _currentNviqId = await getNviqUserId();

      await _loadLocalVehicles();

      await fetchInitialData();
      await _geofenceService.loadGeofences();

      for (final gf in _geofenceService.getGeofencesForVehicle('all')) {
        _geofences[gf.id] = gf;
      }

      await _commandService.loadCommands();
      _alertEngine.init(_onEngineAlert);
      _setupSocket();
      _startAutoRefresh();
      _startAlertStatsTimer();

      await _refreshAnalytics();
      _startAnalyticsTimer();

    } catch (e) {
      _error = 'Init failed: $e';
      if (kDebugMode) debugPrint('FleetProvider._init: $e');
    }
    _loading = false;
    notifyListeners();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // DAILY ANALYTICS REFRESH
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _refreshAnalytics() async {
    if (_analyticsLoading) return;

    final today = DateTime.now();
    if (_lastAnalyticsDate != null &&
        (_lastAnalyticsDate!.day != today.day ||
         _lastAnalyticsDate!.month != today.month)) {
      _dailyAnalytics.clear();
      if (kDebugMode) {
        debugPrint('📅 FleetProvider: midnight rollover — analytics cleared');
      }
    }
    _lastAnalyticsDate = today;

    _analyticsLoading = true;
    notifyListeners();

    try {
      final Map<String, DailyAnalytics> analytics =
          await ApiService().fetchTodayAnalytics();

      if (analytics.isNotEmpty) {
        _dailyAnalytics.addAll(analytics);

        for (final entry in analytics.entries) {
          final vid = entry.key;
          final a   = entry.value;
          if (_vehicles.containsKey(vid)) {
            _vehicles[vid] = _vehicles[vid]!.copyWithAnalytics(
              todayDistanceKm: a.totalDistanceKm,
              engineHours:     a.engineHours,
              idleHours:       a.idleHours,
              runningHours:    a.runningHours,
              maxSpeed:        a.maxSpeed,
              avgSpeed:        a.avgSpeed,
              tripCount:       a.tripCount,
            );
          }
        }

        if (kDebugMode) {
          debugPrint(
            '📊 FleetProvider: analytics loaded for ${analytics.length} vehicles — '
            'fleet today dist=${fleetTodayDistanceKm.toStringAsFixed(2)}km '
            'eng=${fleetTodayEngineHours.toStringAsFixed(2)}h');
        }
      }
    } catch (e) {
      if (kDebugMode) debugPrint('FleetProvider._refreshAnalytics: ❌ $e');
    }

    _analyticsLoading = false;
    notifyListeners();
  }

  void _startAnalyticsTimer() {
    _analyticsTimer?.cancel();
    _analyticsTimer = Timer.periodic(
      const Duration(milliseconds: _kAnalyticsRefreshMs),
      (_) => _refreshAnalytics(),
    );
  }

  Future<void> refreshAnalytics() => _refreshAnalytics();

  // ══════════════════════════════════════════════════════════════════════════
  // USER-SCOPED VEHICLE PERSISTENCE
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> loadUserVehicles(String nviqId) async {
    if (nviqId.isEmpty) return;
    _currentNviqId = nviqId;
    _vehicles.clear();
    await _loadLocalVehicles();
    notifyListeners();
  }

  Future<void> _loadLocalVehicles() async {
    if (_currentNviqId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw   = prefs.getString(_vehiclesKey);
      if (raw == null || raw.isEmpty) return;

      final List<dynamic> list = jsonDecode(raw) as List<dynamic>;
      for (final item in list) {
        try {
          final v = VehicleModel.fromMap(
              Map<String, dynamic>.from(item as Map));
          if (v.id.isNotEmpty) _vehicles[v.id] = v;
        } catch (e) {
          if (kDebugMode) debugPrint('_loadLocalVehicles parse: $e');
        }
      }
      if (kDebugMode) {
        debugPrint(
            '📦 Loaded ${_vehicles.length} local vehicles for $_currentNviqId');
      }
    } catch (e) {
      if (kDebugMode) debugPrint('_loadLocalVehicles: $e');
    }
  }

  Future<void> _saveLocalVehicles() async {
    if (_currentNviqId.isEmpty) return;
    try {
      final prefs    = await SharedPreferences.getInstance();
      final encoded  = jsonEncode(
          _vehicles.values.map((v) => v.toMap()).toList());
      await prefs.setString(_vehiclesKey, encoded);
    } catch (e) {
      if (kDebugMode) debugPrint('_saveLocalVehicles: $e');
    }
  }

  Future<void> clearUserVehicles(String nviqId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('$_kVehiclesPrefix$nviqId');
      if (nviqId == _currentNviqId) {
        _vehicles.clear();
        notifyListeners();
      }
    } catch (e) {
      if (kDebugMode) debugPrint('clearUserVehicles: $e');
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // DATA FETCHING
  // ══════════════════════════════════════════════════════════════════════════
  Future<void> fetchInitialData() async {
    try {
      final results = await Future.wait([
        ApiService().fetchLiveVehicles(),
        ApiService().fetchAlerts(),
      ]);
      final apiVehicles = results[0] as List<VehicleModel>;
      final alerts      = results[1] as List<AlertModel>;

      for (final v in apiVehicles) {
        final existing = _vehicles[v.id];
        _vehicles[v.id] = existing != null
            ? v.copyWith(liveAddress: existing.liveAddress)
            : v;
      }

      await _saveLocalVehicles();

      _alerts.clear();
      for (final a in alerts) _alerts[a.id] = a;

      _rebuildStatistics();
      notifyListeners();
    } catch (e) {
      _error = 'Failed to load: $e';
      notifyListeners();
    }
  }

  Future<void> refreshVehicles({required bool force}) async {
    try {
      final apiVehicles = await ApiService().fetchLiveVehicles();
      for (final v in apiVehicles) {
        final existing = _vehicles[v.id];
        if (existing == null) {
          final a = _dailyAnalytics[v.id];
          _vehicles[v.id] = a != null
              ? v.copyWithAnalytics(
                  todayDistanceKm: a.totalDistanceKm,
                  engineHours:     a.engineHours,
                  idleHours:       a.idleHours,
                  runningHours:    a.runningHours,
                  maxSpeed:        a.maxSpeed,
                  avgSpeed:        a.avgSpeed,
                  tripCount:       a.tripCount,
                )
              : v;
        } else {
          final finalAddress = existing.liveAddress?.trim().isNotEmpty == true
              ? existing.liveAddress
              : (v.formattedLocationStr ??
                 _pickBestAddress(
                   incoming:    v.formattedLocationStr ?? v.location ?? v.lastKnownLocation?.address,
                   fallbackLat: v.lat ?? existing.lat,
                   fallbackLng: v.lng ?? existing.lng,
                   existing:    existing,
                 ));

          LastKnownLocation? bestLkl =
              v.lastKnownLocation ?? existing.lastKnownLocation;
          if (bestLkl != null &&
              finalAddress != null &&
              (bestLkl.address == null || bestLkl.address!.isEmpty)) {
            bestLkl = LastKnownLocation(
              latitude:  bestLkl.latitude,
              longitude: bestLkl.longitude,
              speed:     bestLkl.speed,
              heading:   bestLkl.heading,
              altitude:  bestLkl.altitude,
              voltage:   bestLkl.voltage,
              odometer:  bestLkl.odometer,
              address:   finalAddress,
              timestamp: bestLkl.timestamp,
            );
          }

          final a = _dailyAnalytics[v.id];

          _vehicles[v.id] = v.copyWith(
            liveAddress:          finalAddress,
            formattedLocationStr: finalAddress,
            lastKnownLocation:    bestLkl,
          ).copyWithAnalytics(
            todayDistanceKm: a?.totalDistanceKm,
            engineHours:     a?.engineHours,
            idleHours:       a?.idleHours,
            runningHours:    a?.runningHours,
            maxSpeed:        a?.maxSpeed,
            avgSpeed:        a?.avgSpeed,
            tripCount:       a?.tripCount,
          );
        }
      }
      await _saveLocalVehicles();
      notifyListeners();
    } catch (e) {
      if (kDebugMode) debugPrint('refreshVehicles: $e');
    }
  }

  Future<List<AlertModel>> refreshAlerts({required bool showLoading}) async {
    if (showLoading) {
      _alertsLoading = true;
      _alertError    = null;
      notifyListeners();
    }
    try {
      final alerts = await ApiService().fetchAlerts();
      for (final a in alerts) {
        final existing = _alerts[a.id];
        if (existing == null ||
            a.timestamp.isAfter(existing.timestamp)) {
          _alerts[a.id] = a;
        }
      }
      _alertsLoading = false;
      _rebuildStatistics();
      notifyListeners();
      return alerts;
    } catch (e) {
      _alertsLoading = false;
      _alertError    = 'Failed to load alerts';
      notifyListeners();
      return [];
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // REAL-TIME ALERT ENGINE
  // ══════════════════════════════════════════════════════════════════════════
  void _onEngineAlert(AlertModel alert) {
    addAlert(alert);
  }

  void _processMovementAlerts(
      Map<String, dynamic> data, VehicleModel vehicle) {
    final speed      = vehicle.speed;
    final vid        = vehicle.id;
    final vReg       = vehicle.vehicleReg ?? '';
    final vName      = vehicle.name;
    final poc        = vehicle.pocName;
    final pocContact = vehicle.pocContact;
    final vType      = vehicle.type.name;
    final lat        = vehicle.lat;
    final lng        = vehicle.lng;
    final now        = DateTime.now();

    // ── Overspeed ─────────────────────────────────────────────────────────
    if (speed >= _speedThresholds.extremeOverspeedKmh) {
      if (!_throttle.isSuppressed(vid, AlertType.extremeOverspeed)) {
        _throttle.record(vid, AlertType.extremeOverspeed);
        addAlert(AlertModel(
          id:          '${vid}_extreme_${now.millisecondsSinceEpoch}',
          vehicleId:   vid,
          vehicleReg:  vReg,
          vehicleName: vName,
          title:       'Extreme Overspeed',
          message:     '$vName is travelling at ${speed.toStringAsFixed(0)} km/h — '
                       'critically above the ${_speedThresholds.extremeOverspeedKmh.toStringAsFixed(0)} km/h limit.',
          type:        AlertType.extremeOverspeed,
          priority:    AlertPriority.critical,
          timestamp:   now,
          latitude:    lat,
          longitude:   lng,
          speed:       speed,
          pocName:     poc,
          pocContact:  pocContact,
          vehicleType: vType,
        ));
      }
    } else if (speed >= _speedThresholds.overspeedKmh) {
      if (!_throttle.isSuppressed(vid, AlertType.overspeed)) {
        _throttle.record(vid, AlertType.overspeed);
        addAlert(AlertModel(
          id:          '${vid}_overspeed_${now.millisecondsSinceEpoch}',
          vehicleId:   vid,
          vehicleReg:  vReg,
          vehicleName: vName,
          title:       'Overspeed Detected',
          message:     '$vName exceeded the speed limit at ${speed.toStringAsFixed(0)} km/h '
                       '(limit: ${_speedThresholds.overspeedKmh.toStringAsFixed(0)} km/h).',
          type:        AlertType.overspeed,
          priority:    AlertPriority.high,
          timestamp:   now,
          latitude:    lat,
          longitude:   lng,
          speed:       speed,
          pocName:     poc,
          pocContact:  pocContact,
          vehicleType: vType,
        ));
      }
    }

    // ── Harsh Braking ──────────────────────────────────────────────────────
    final prevSpeed = _lastSpeed[vid];
    if (prevSpeed != null) {
      final decel = prevSpeed - speed;
      if (decel >= 25 && !_throttle.isSuppressed(vid, AlertType.harshBraking)) {
        _throttle.record(vid, AlertType.harshBraking);
        addAlert(AlertModel(
          id:          '${vid}_braking_${now.millisecondsSinceEpoch}',
          vehicleId:   vid,
          vehicleReg:  vReg,
          vehicleName: vName,
          title:       'Harsh Braking',
          message:     '$vName applied emergency brakes — speed dropped from '
                       '${prevSpeed.toStringAsFixed(0)} to ${speed.toStringAsFixed(0)} km/h.',
          type:        AlertType.harshBraking,
          priority:    AlertPriority.high,
          timestamp:   now,
          latitude:    lat,
          longitude:   lng,
          speed:       speed,
          pocName:     poc,
          pocContact:  pocContact,
          vehicleType: vType,
        ));
      }

      final accel = speed - prevSpeed;
      if (accel >= 25 && !_throttle.isSuppressed(vid, AlertType.harshAcceleration)) {
        _throttle.record(vid, AlertType.harshAcceleration);
        addAlert(AlertModel(
          id:          '${vid}_accel_${now.millisecondsSinceEpoch}',
          vehicleId:   vid,
          vehicleReg:  vReg,
          vehicleName: vName,
          title:       'Harsh Acceleration',
          message:     '$vName accelerated aggressively from '
                       '${prevSpeed.toStringAsFixed(0)} to ${speed.toStringAsFixed(0)} km/h.',
          type:        AlertType.harshAcceleration,
          priority:    AlertPriority.medium,
          timestamp:   now,
          latitude:    lat,
          longitude:   lng,
          speed:       speed,
          pocName:     poc,
          pocContact:  pocContact,
          vehicleType: vType,
        ));
      }
    }
    _lastSpeed[vid] = speed;

    // ── Idling detection ──────────────────────────────────────────────────
    final ignition = data['ignition'] as bool? ??
        data['isOnline'] as bool? ?? false;
    if (ignition && speed == 0) {
      _idleStartTimes.putIfAbsent(vid, () => now);
      final idleDuration = now.difference(_idleStartTimes[vid]!);
      if (idleDuration >= _idleThreshold &&
          !_throttle.isSuppressed(vid, AlertType.idling)) {
        _throttle.record(vid, AlertType.idling);
        addAlert(AlertModel(
          id:          '${vid}_idle_${now.millisecondsSinceEpoch}',
          vehicleId:   vid,
          vehicleReg:  vReg,
          vehicleName: vName,
          title:       'Extended Idling',
          message:     '$vName has been idling for ${idleDuration.inMinutes} minutes '
                       'with engine on.',
          type:        AlertType.idling,
          priority:    AlertPriority.medium,
          timestamp:   now,
          latitude:    lat,
          longitude:   lng,
          speed:       speed,
          pocName:     poc,
          pocContact:  pocContact,
          vehicleType: vType,
        ));
      }
    } else {
      _idleStartTimes.remove(vid);
    }

    // ── Ignition On / Off ─────────────────────────────────────────────────
    final rawIgnition = data['ignition'];
    if (rawIgnition is bool) {
      final prevVehicle = _vehicles[vid];
      final prevIgn     = prevVehicle?.isOnline ?? false;
      if (rawIgnition != prevIgn) {
        final alertType = rawIgnition ? AlertType.ignitionOn : AlertType.ignitionOff;
        if (!_throttle.isSuppressed(vid, alertType)) {
          _throttle.record(vid, alertType);
          addAlert(AlertModel(
            id:          '${vid}_ign_${now.millisecondsSinceEpoch}',
            vehicleId:   vid,
            vehicleReg:  vReg,
            vehicleName: vName,
            title:       rawIgnition ? 'Ignition On' : 'Ignition Off',
            message:     '$vName ignition turned ${rawIgnition ? "ON" : "OFF"}.',
            type:        alertType,
            priority:    AlertPriority.low,
            timestamp:   now,
            latitude:    lat,
            longitude:   lng,
            speed:       speed,
            pocName:     poc,
            pocContact:  pocContact,
            vehicleType: vType,
          ));
        }
      }
    }

    // ── Power Cut ─────────────────────────────────────────────────────────
    final powerCut = data['powerCut'] as bool? ?? false;
    if (powerCut && !_throttle.isSuppressed(vid, AlertType.powerCut)) {
      _throttle.record(vid, AlertType.powerCut);
      addAlert(AlertModel(
        id:          '${vid}_power_${now.millisecondsSinceEpoch}',
        vehicleId:   vid,
        vehicleReg:  vReg,
        vehicleName: vName,
        title:       'Power Cut Detected',
        message:     'External power supply disconnected from $vName. '
                     'Running on internal battery.',
        type:        AlertType.powerCut,
        priority:    AlertPriority.critical,
        timestamp:   now,
        latitude:    lat,
        longitude:   lng,
        speed:       speed,
        pocName:     poc,
        pocContact:  pocContact,
        vehicleType: vType,
      ));
    }

    // ── Unauthorized Movement ─────────────────────────────────────────────
    final unauthorized = data['unauthorizedMovement'] as bool? ?? false;
    if (unauthorized && !_throttle.isSuppressed(vid, AlertType.unauthorizedMovement)) {
      _throttle.record(vid, AlertType.unauthorizedMovement);
      addAlert(AlertModel(
        id:          '${vid}_unauth_${now.millisecondsSinceEpoch}',
        vehicleId:   vid,
        vehicleReg:  vReg,
        vehicleName: vName,
        title:       'Unauthorized Movement',
        message:     '$vName is moving without ignition — possible tampering or theft.',
        type:        AlertType.unauthorizedMovement,
        priority:    AlertPriority.critical,
        timestamp:   now,
        latitude:    lat,
        longitude:   lng,
        speed:       speed,
        pocName:     poc,
        pocContact:  pocContact,
        vehicleType: vType,
      ));
    }

    // ── Low Fuel ──────────────────────────────────────────────────────────
    final fuelLevel = _d(data['fuel'], null);
    if (fuelLevel != null && fuelLevel < 10 &&
        !_throttle.isSuppressed(vid, AlertType.lowFuel)) {
      _throttle.record(vid, AlertType.lowFuel);
      addAlert(AlertModel(
        id:          '${vid}_fuel_${now.millisecondsSinceEpoch}',
        vehicleId:   vid,
        vehicleReg:  vReg,
        vehicleName: vName,
        title:       'Low Fuel Warning',
        message:     '$vName fuel level is critically low at ${fuelLevel.toStringAsFixed(0)}%.',
        type:        AlertType.lowFuel,
        priority:    AlertPriority.high,
        timestamp:   now,
        latitude:    lat,
        longitude:   lng,
        speed:       speed,
        pocName:     poc,
        pocContact:  pocContact,
        vehicleType: vType,
      ));
    }

    // ── Low Battery ───────────────────────────────────────────────────────
    final voltage = _d(
        data['voltage'] ??
            (data['lastKnownLocation'] as Map?)?['voltage'],
        null);
    if (voltage != null && voltage < 11.5 &&
        !_throttle.isSuppressed(vid, AlertType.lowBattery)) {
      _throttle.record(vid, AlertType.lowBattery);
      addAlert(AlertModel(
        id:          '${vid}_batt_${now.millisecondsSinceEpoch}',
        vehicleId:   vid,
        vehicleReg:  vReg,
        vehicleName: vName,
        title:       'Low Battery Voltage',
        message:     '$vName battery voltage is ${voltage.toStringAsFixed(1)}V — '
                     'below the safe threshold of 11.5V.',
        type:        AlertType.lowBattery,
        priority:    AlertPriority.high,
        timestamp:   now,
        latitude:    lat,
        longitude:   lng,
        speed:       speed,
        pocName:     poc,
        pocContact:  pocContact,
        vehicleType: vType,
      ));
    }

    // ── GPS Signal Lost ───────────────────────────────────────────────────
    final gpsSignal = data['gpsSignal'] as bool? ?? data['gps'] as bool? ?? true;
    if (!gpsSignal && !_throttle.isSuppressed(vid, AlertType.gpsLost)) {
      _throttle.record(vid, AlertType.gpsLost);
      addAlert(AlertModel(
        id:          '${vid}_gps_${now.millisecondsSinceEpoch}',
        vehicleId:   vid,
        vehicleReg:  vReg,
        vehicleName: vName,
        title:       'GPS Signal Lost',
        message:     '$vName has lost GPS signal. Location may be inaccurate.',
        type:        AlertType.gpsLost,
        priority:    AlertPriority.medium,
        timestamp:   now,
        latitude:    lat,
        longitude:   lng,
        speed:       speed,
        pocName:     poc,
        pocContact:  pocContact,
        vehicleType: vType,
      ));
    }

    // ── Geofence check ────────────────────────────────────────────────────
    if (lat != null && lng != null) {
      _checkGeofenceAlerts(vehicle, lat, lng, now);
    }
  }

  void _checkGeofenceAlerts(
      VehicleModel vehicle, double lat, double lng, DateTime now) {
    final vid  = vehicle.id;
    final vReg = vehicle.vehicleReg ?? '';

    for (final gf in _geofenceService.getGeofencesForVehicle(vid)) {
      final dist   = _haversineMetres(lat, lng, gf.latitude, gf.longitude);
      final inside = dist <= gf.radiusMeters;
      final wasInside =
          _insideGeofence['${vid}_${gf.id}'] ?? inside;

      if (inside != wasInside) {
        _insideGeofence['${vid}_${gf.id}'] = inside;
        final alertType = inside
            ? AlertType.geofenceEnter
            : AlertType.geofenceExit;

        if (!_throttle.isSuppressed(vid, alertType)) {
          _throttle.record(vid, alertType);
          addAlert(AlertModel(
            id:          '${vid}_${gf.id}_${inside ? "enter" : "exit"}_${now.millisecondsSinceEpoch}',
            vehicleId:   vid,
            vehicleReg:  vReg,
            vehicleName: vehicle.name,
            title:       inside
                ? 'Geofence Entered: ${gf.name}'
                : 'Geofence Exited: ${gf.name}',
            message:     '${vehicle.name} ${inside ? "entered" : "exited"} '
                         'the geofence zone "${gf.name}".',
            type:        alertType,
            priority:    inside ? AlertPriority.medium : AlertPriority.high,
            timestamp:   now,
            latitude:    lat,
            longitude:   lng,
            speed:       vehicle.speed,
            pocName:     vehicle.pocName,
            pocContact:  vehicle.pocContact,
            vehicleType: vehicle.type.name,
          ));
        }
      } else {
        _insideGeofence['${vid}_${gf.id}'] = inside;
      }
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // SOCKET SETUP
  // ══════════════════════════════════════════════════════════════════════════
  void _setupSocket() {
    final socket = SocketService();

    socket.onConnectionChange = (connected, _) {
      _socketConnected = connected;
      if (kDebugMode) {
        debugPrint('Socket ${connected ? "connected" : "disconnected"}');
      }
      notifyListeners();
    };

    socket.onInitialData = (vehicles) {
      for (final v in vehicles) {
        final existing = _vehicles[v.id];
        _vehicles[v.id] = existing != null
            ? v.copyWith(liveAddress: existing.liveAddress)
            : v;
      }
      notifyListeners();
    };

    socket.onVehicleMovement = (data) {
      _liveTrackingHandler?.call(data);

      final event = data['_socketEvent']?.toString();
      final id    = _extractId(data);
      if (id.isEmpty) return;

      if (event == 'removed') {
        _throttle.clearVehicle(id);
        _idleStartTimes.remove(id);
        _lastSpeed.remove(id);
        _vehicles.remove(id);
        _saveLocalVehicles();
        notifyListeners();
        return;
      }

      if (event == 'added' ||
          (!_vehicles.containsKey(id) && data['name'] != null)) {
        try {
          final v = VehicleModel.fromMap(_norm(data));
          if (v.id.isNotEmpty) {
            final a = _dailyAnalytics[v.id];
            _vehicles[v.id] = a != null
                ? v.copyWithAnalytics(
                    todayDistanceKm: a.totalDistanceKm,
                    engineHours:     a.engineHours,
                    idleHours:       a.idleHours,
                    runningHours:    a.runningHours,
                    maxSpeed:        a.maxSpeed,
                    avgSpeed:        a.avgSpeed,
                    tripCount:       a.tripCount,
                  )
                : v;
            _saveLocalVehicles();
            notifyListeners();
          }
        } catch (e) {
          if (kDebugMode) debugPrint('Socket add vehicle error: $e');
        }
        return;
      }

      final existing = _vehicles[id];
      if (existing == null) return;

      final resolvedAddress = _resolveAddress(data, existing);

      LastKnownLocation? updatedLkl = existing.lastKnownLocation;
      if (resolvedAddress != null) {
        if (updatedLkl != null) {
          updatedLkl = LastKnownLocation(
            latitude:  updatedLkl.latitude,
            longitude: updatedLkl.longitude,
            speed:     updatedLkl.speed,
            heading:   updatedLkl.heading,
            altitude:  updatedLkl.altitude,
            voltage:   updatedLkl.voltage,
            odometer:  updatedLkl.odometer,
            address:   resolvedAddress,
            timestamp: updatedLkl.timestamp,
          );
        } else {
          final lat = _d(data['lat'] ?? data['latitude'], existing.lat);
          final lng = _d(data['lng'] ?? data['longitude'], existing.lng);
          updatedLkl = LastKnownLocation(
            latitude:  lat,
            longitude: lng,
            address:   resolvedAddress,
            timestamp: DateTime.now(),
          );
        }
      }

      final newIsOnline = data['isOnline'] is bool
          ? data['isOnline'] as bool
          : existing.isOnline;

      final updated = existing.copyWith(
        lat:                  _d(data['lat'],     existing.lat),
        lng:                  _d(data['lng'],     existing.lng),
        speed:                _d(data['speed'],   existing.speed),
        heading:              _d(data['heading'], existing.heading),
        gpsSignal:            data['gpsSignal'] is bool
            ? data['gpsSignal'] as bool
            : existing.gpsSignal,
        isLive:               data['isLive'] is bool
            ? data['isLive'] as bool
            : true,
        isOnline:             newIsOnline,
        lastUpdate:           DateTime.now(),
        status:               _parseStatus(data['status']) ?? existing.status,
        liveAddress:          resolvedAddress,
        formattedLocationStr: resolvedAddress,
        location:             existing.location,
        lastKnownLocation:    updatedLkl ?? existing.lastKnownLocation,
      );

      _vehicles[id] = updated;

      _processMovementAlerts(data, updated);
      _alertEngine.processMovement(data, updated);

      if (updated.lat != null && updated.lng != null) {
        _geofenceService.checkGeofences(id, updated.lat!, updated.lng!);
      }

      _saveLocalVehicles();
      notifyListeners();
    };

    socket.onNewAlert = (alert) {
      try {
        final a = AlertModel.fromJson(alert as Map<String, dynamic>);
        addAlert(a);
      } catch (e) {
        if (kDebugMode) debugPrint('onNewAlert parse error: $e');
        _alertEngine.processBackendAlert(alert);
      }
    };

    socket.onDeviceOnline  = (imei, _) => _setOnlineState(imei, true);
    socket.onDeviceOffline = (imei)    => _setOnlineState(imei, false);
    socket.connect();
  }

  void _setOnlineState(String imei, bool online) {
    for (final key in _vehicles.keys.toList()) {
      final v = _vehicles[key]!;
      if (v.vehicleReg?.toUpperCase() == imei.toUpperCase()) {
        _vehicles[key] = v.copyWith(
          isOnline:  online,
          isLive:    online,
          gpsSignal: online,
        );
        final now       = DateTime.now();
        final alertType = online ? AlertType.ignitionOn : AlertType.ignitionOff;
        if (!_throttle.isSuppressed(key, alertType)) {
          _throttle.record(key, alertType);
          addAlert(AlertModel(
            id:          '${key}_devstate_${now.millisecondsSinceEpoch}',
            vehicleId:   key,
            vehicleReg:  v.vehicleReg ?? '',
            vehicleName: v.name,
            title:       online ? 'Device Online' : 'Device Offline',
            message:     '${v.name} tracker went ${online ? "online" : "offline"}.',
            type:        alertType,
            priority:    online ? AlertPriority.low : AlertPriority.medium,
            timestamp:   now,
            pocName:     v.pocName,
            pocContact:  v.pocContact,
          ));
        }
        notifyListeners();
        break;
      }
    }
  }

  void setVehicleMovementHandler(
      void Function(Map<String, dynamic>)? handler) {
    _liveTrackingHandler = handler;
  }

  void updateVehiclePositionFromSocket(
      String id, Map<String, dynamic> data) {
    final existing = _vehicles[id];
    if (existing == null) return;

    final resolvedAddress = _resolveAddress(data, existing);

    _vehicles[id] = existing.copyWith(
      lat:                  _d(data['lat'],     existing.lat),
      lng:                  _d(data['lng'],     existing.lng),
      speed:                _d(data['speed'],   existing.speed),
      heading:              _d(data['heading'], existing.heading),
      gpsSignal:            data['gpsSignal'] is bool
          ? data['gpsSignal'] as bool
          : existing.gpsSignal,
      lastUpdate:           DateTime.now(),
      liveAddress:          resolvedAddress,
      formattedLocationStr: resolvedAddress,
    );
    notifyListeners();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // ALERT CRUD
  // ══════════════════════════════════════════════════════════════════════════
  void addAlert(AlertModel alert) {
    final existing = _alerts[alert.id];
    if (existing != null &&
        !alert.timestamp.isAfter(existing.timestamp)) return;
    _alerts[alert.id] = alert;
    _rebuildStatistics();
    notifyListeners();
  }

  void removeAlert(String id) {
    _alerts.remove(id);
    _rebuildStatistics();
    notifyListeners();
  }

  void clearAllAlerts() {
    _alerts.clear();
    _rebuildStatistics();
    notifyListeners();
  }

  void markAlertRead(String id) {
    final a = _alerts[id];
    if (a == null) return;
    _alerts[id] = a.copyWith(isRead: true);
    _rebuildStatistics();
    notifyListeners();
  }

  void markAllAlertsRead() {
    bool changed = false;
    for (final k in _alerts.keys.toList()) {
      final a = _alerts[k]!;
      if (!a.isRead) {
        _alerts[k] = a.copyWith(isRead: true);
        changed = true;
      }
    }
    if (changed) {
      _rebuildStatistics();
      notifyListeners();
    }
  }

  Future<void> acknowledgeAlert(String id) async {
    final a = _alerts[id];
    if (a == null) return;
    _alerts[id] = a.copyWith(isRead: true, isAcknowledged: true);
    _rebuildStatistics();
    notifyListeners();
    ApiService().acknowledgeAlert(id).catchError((_) {});
  }

  Future<void> acknowledgeAllAlerts() async {
    markAllAlertsRead();
    for (final k in _alerts.keys.toList()) {
      final a = _alerts[k]!;
      if (!a.isAcknowledged) {
        _alerts[k] = a.copyWith(isRead: true, isAcknowledged: true);
      }
    }
    _rebuildStatistics();
    notifyListeners();
    ApiService().acknowledgeAllAlerts().catchError((_) {});
  }

  // ── Filter & Search ────────────────────────────────────────────────────────
  void setSearchQuery(String query) {
    _filterState = _filterState.copyWith(searchQuery: query);
    notifyListeners();
  }

  void setPriorityFilter(AlertPriority? priority) {
    _filterState = priority == null
        ? _filterState.copyWith(clearPriority: true)
        : _filterState.copyWith(priority: priority);
    notifyListeners();
  }

  void setTypeFilter(AlertType? type) {
    _filterState = type == null
        ? _filterState.copyWith(clearType: true)
        : _filterState.copyWith(type: type);
    notifyListeners();
  }

  void setVehicleFilter(String? vehicleId) {
    _filterState = vehicleId == null
        ? _filterState.copyWith(clearVehicle: true)
        : _filterState.copyWith(vehicleId: vehicleId);
    notifyListeners();
  }

  void toggleUnreadFilter() {
    _filterState = _filterState.copyWith(
        unreadOnly: !_filterState.unreadOnly);
    notifyListeners();
  }

  void clearFilters() {
    _filterState = const AlertFilterState();
    notifyListeners();
  }

  List<AlertModel> _applyFilters(List<AlertModel> source) {
    var list = source;
    final f  = _filterState;

    if (f.priority != null) {
      list = list.where((a) => a.priority == f.priority).toList();
    }
    if (f.type != null) {
      list = list.where((a) => a.type == f.type).toList();
    }
    if (f.vehicleId != null) {
      list = list.where((a) => a.vehicleId == f.vehicleId).toList();
    }
    if (f.unreadOnly) {
      list = list.where((a) => !a.isRead).toList();
    }
    if (f.searchQuery.isNotEmpty) {
      final q = f.searchQuery.toLowerCase();
      list = list
          .where((a) =>
              a.title.toLowerCase().contains(q) ||
              a.message.toLowerCase().contains(q) ||
              a.vehicleReg.toLowerCase().contains(q) ||
              a.displayVehicle.toLowerCase().contains(q) ||
              (a.pocName?.toLowerCase().contains(q) ?? false))
          .toList();
    }

    list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return list;
  }

  // ── Statistics ─────────────────────────────────────────────────────────────
  void _rebuildStatistics() {
    final all       = _alerts.values;
    final byType    = <AlertType, int>{};
    final byVehicle = <String, int>{};
    DateTime? lastTime;

    for (final a in all) {
      byType[a.type]         = (byType[a.type]         ?? 0) + 1;
      byVehicle[a.vehicleId] = (byVehicle[a.vehicleId] ?? 0) + 1;
      if (lastTime == null || a.timestamp.isAfter(lastTime)) {
        lastTime = a.timestamp;
      }
    }

    _statistics = AlertStatistics(
      total:         all.length,
      unread:        all.where((a) => !a.isRead).length,
      acknowledged:  all.where((a) => a.isAcknowledged).length,
      critical:      all.where((a) => a.priority == AlertPriority.critical).length,
      high:          all.where((a) => a.priority == AlertPriority.high).length,
      medium:        all.where((a) => a.priority == AlertPriority.medium).length,
      low:           all.where((a) => a.priority == AlertPriority.low).length,
      byType:        byType,
      byVehicle:     byVehicle,
      lastAlertTime: lastTime,
    );
  }

  void _startAlertStatsTimer() {
    _alertStatsTimer?.cancel();
    _alertStatsTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      _rebuildStatistics();
      notifyListeners();
    });
  }

  // ══════════════════════════════════════════════════════════════════════════
  // VEHICLE CRUD
  // ══════════════════════════════════════════════════════════════════════════
  void selectVehicle(String id) {
    _selectedVehicleId = id;
    notifyListeners();
  }

  Future<bool> addVehicle(VehicleModel vehicle) async {
    _vehicles[vehicle.id] = vehicle;
    await _saveLocalVehicles();
    notifyListeners();
    try {
      await ApiService().registerVehicle(vehicle.toMap());
      await refreshVehicles(force: true);
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('addVehicle: $e');
      return false;
    }
  }

  Future<bool> registerVehicleWithImei({
    required VehicleModel vehicle,
    required String       imei,
  }) async {
    if (_currentNviqId.isEmpty) {
      if (kDebugMode) {
        debugPrint('registerVehicleWithImei: no user scoped, aborting');
      }
      return false;
    }

    _vehicles[vehicle.id] = vehicle;
    await _saveLocalVehicles();
    notifyListeners();

    try {
      final payload = {
        'name':       vehicle.name,
        'vehicleReg': vehicle.vehicleReg ?? vehicle.name,
        'type':       vehicle.type.name,
        'pocName':    vehicle.pocName,
        'pocContact': vehicle.pocContact,
        'latitude':   vehicle.lat,
        'longitude':  vehicle.lng,
        'fuel':       vehicle.fuel,
        'imei':       imei,
        'ownerId':    _currentNviqId,
      };
      final ok = await ApiService().registerVehicle(payload);
      if (ok) await refreshVehicles(force: true);
      return ok;
    } catch (e) {
      if (kDebugMode) debugPrint('registerVehicleWithImei: $e');
      return false;
    }
  }

  bool updateVehicle(String id, VehicleModel updated) {
    if (!_vehicles.containsKey(id)) return false;
    _vehicles[id] = updated;
    _saveLocalVehicles();
    notifyListeners();
    ApiService().updateVehicle(id, updated.toMap()).catchError((_) {});
    return true;
  }

  bool removeVehicle(String id) {
    _throttle.clearVehicle(id);
    _idleStartTimes.remove(id);
    _lastSpeed.remove(id);
    _alertEngine.clearVehicle(id);
    _dailyAnalytics.remove(id);
    _vehicles.remove(id);
    _saveLocalVehicles();
    notifyListeners();
    ApiService().deleteVehicle(id).catchError((_) {});
    return true;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // updateVehicleAnalytics — live socket delta merged into analytics map
  // ══════════════════════════════════════════════════════════════════════════
  void updateVehicleAnalytics({
    required String vehicleId,
    required double speed,
    required double distanceKm,
    required double todayKm,
    required double totalKm,
    required int    satellites,
    required double accuracy,
  }) {
    final existing = _dailyAnalytics[vehicleId];
    if (existing != null && todayKm > existing.totalDistanceKm) {
      _dailyAnalytics[vehicleId] = existing.copyWith(
        totalDistanceKm: todayKm,
        maxSpeed: speed > existing.maxSpeed ? speed : existing.maxSpeed,
      );
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PROFILE
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> updateUserProfile({
    required String name,
    required String email,
    required String location,
    required String plan,
  }) async {
    final newId = await getNviqUserId();
    if (newId != _currentNviqId) {
      _currentNviqId = newId;
      await _loadLocalVehicles();
    }
    notifyListeners();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // AUTO REFRESH
  // ══════════════════════════════════════════════════════════════════════════
  void _startAutoRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) async {
      await refreshVehicles(force: false);
    });
  }

  // ══════════════════════════════════════════════════════════════════════════
  // COMMANDS
  // ══════════════════════════════════════════════════════════════════════════
  void sendRelayCommand(String id) {
    ApiService().sendCommand(id, 'relay').catchError((_) {});
  }

  void sendCommand(String id, String command) {
    ApiService().sendCommand(id, command).catchError((_) {});
  }

  List<CommandModel> getCommandsForVehicle(String vehicleId) =>
      _commandService.getCommandsForVehicle(vehicleId);

  Future<void> sendCommandToVehicle({
    required String      vehicleId,
    required CommandType commandType,
    required String      description,
  }) async {
    final command = CommandModel(
      id:          '${vehicleId}_${DateTime.now().millisecondsSinceEpoch}',
      vehicleId:   vehicleId,
      type:        commandType,
      description: description,
      status:      CommandStatus.pending,
      createdAt:   DateTime.now(),
    );

    _commands[command.id] = command;
    notifyListeners();

    await _commandService.sendCommand(command);
    _commands[command.id] = command;
    notifyListeners();
  }

  Future<void> cutEngineCommand(String vehicleId)     =>
      sendCommandToVehicle(vehicleId: vehicleId,
          commandType: CommandType.cutEngine,       description: 'Cut engine');
  Future<void> restoreEngineCommand(String vehicleId) =>
      sendCommandToVehicle(vehicleId: vehicleId,
          commandType: CommandType.restoreEngine,   description: 'Restore engine');
  Future<void> soundHornCommand(String vehicleId)     =>
      sendCommandToVehicle(vehicleId: vehicleId,
          commandType: CommandType.soundHorn,       description: 'Sound horn');
  Future<void> rebootDeviceCommand(String vehicleId)  =>
      sendCommandToVehicle(vehicleId: vehicleId,
          commandType: CommandType.rebootDevice,    description: 'Reboot device');
  Future<void> requestLocationCommand(String vehicleId) =>
      sendCommandToVehicle(vehicleId: vehicleId,
          commandType: CommandType.requestLocation, description: 'Request location');

  // ══════════════════════════════════════════════════════════════════════════
  // GEOFENCE
  // ══════════════════════════════════════════════════════════════════════════
  List<GeofenceModel> getGeofencesForVehicle(String vehicleId) =>
      _geofenceService.getGeofencesForVehicle(vehicleId);

  Future<void> createGeofence({
    required String            vehicleId,
    required String            name,
    required double            lat,
    required double            lng,
    required double            radiusMeters,
    required GeofenceAlertType alertType,
  }) async {
    final geofence = GeofenceModel(
      id:           '${vehicleId}_${DateTime.now().millisecondsSinceEpoch}',
      name:         name,
      vehicleId:    vehicleId,
      latitude:     lat,
      longitude:    lng,
      radiusMeters: radiusMeters,
      alertType:    alertType,
      status:       GeofenceStatus.active,
      createdAt:    DateTime.now(),
    );

    await _geofenceService.saveGeofence(geofence);
    _geofences[geofence.id] = geofence;
    notifyListeners();
  }

  Future<void> deleteGeofence(String geofenceId) async {
    await _geofenceService.deleteGeofence(geofenceId);
    _geofences.remove(geofenceId);
    notifyListeners();
  }

  void updateGeofenceStatus(String geofenceId, GeofenceStatus status) {
    final local = _geofences[geofenceId];
    if (local != null) {
      _geofences[geofenceId] = local.copyWith(
        status:      status,
        triggeredAt: status == GeofenceStatus.triggered
            ? DateTime.now()
            : local.triggeredAt,
      );
      notifyListeners();
      return;
    }

    final fromService = _geofenceService.getGeofencesForVehicle('all');
    final serviceGf   = fromService.cast<GeofenceModel?>()
        .firstWhere((g) => g?.id == geofenceId, orElse: () => null);
    if (serviceGf != null) {
      final updated = serviceGf.copyWith(
        status:      status,
        triggeredAt: status == GeofenceStatus.triggered
            ? DateTime.now()
            : serviceGf.triggeredAt,
      );
      _geofences[geofenceId] = updated;
      _geofenceService.saveGeofence(updated).catchError((_) {});
      notifyListeners();
    }
  }

  void checkGeofencesForVehicle(String vehicleId, double lat, double lng) =>
      _geofenceService.checkGeofences(vehicleId, lat, lng);

  // ══════════════════════════════════════════════════════════════════════════
  // TRIP HISTORY  ← FIX 7: Now calls ApiService backend first
  // ══════════════════════════════════════════════════════════════════════════

  /// Fetches GPS route points for a vehicle on a given date.
  ///
  /// Priority order:
  ///   1. Real backend  → GET /api/trips/history?vehicleId=X&date=Y
  ///      Returns raw GPS log points with lat/lng/speed/timestamp.
  ///   2. Local fallback → SharedPreferences manual trips (TripStorageService)
  ///      Used only when the backend returns null or an empty list.
  Future<List<Map<String, dynamic>>> fetchTripHistory(
      String vehicleId, DateTime date) async {
    try {
      if (kDebugMode) {
        debugPrint(
          '📍 FleetProvider.fetchTripHistory: $vehicleId '
          'on ${date.toIso8601String().substring(0, 10)}',
        );
      }

      // ── Step 1: Try real backend ─────────────────────────────────────────
      final dynamic apiRaw = await ApiService().fetchTripHistory(vehicleId, date);

      if (apiRaw != null) {
        // Backend may return a List directly or a Map with a nested list
        List<Map<String, dynamic>> points = [];

        if (apiRaw is List) {
          points = apiRaw.whereType<Map<String, dynamic>>().toList();
        } else if (apiRaw is Map<String, dynamic>) {
          // Unwrap common wrapper shapes: { points: [...] } or { data: [...] }
          final inner = apiRaw['points'] ?? apiRaw['data'] ?? apiRaw['records'];
          if (inner is List) {
            points = inner.whereType<Map<String, dynamic>>().toList();
          }
        }

        if (points.isNotEmpty) {
          if (kDebugMode) {
            debugPrint(
              '✅ fetchTripHistory: ${points.length} GPS points from backend '
              'for $vehicleId on ${date.toIso8601String().substring(0, 10)}',
            );
          }
          // Normalise field names so _JourneyDataService can parse them
          // regardless of whether the backend sends 'lat'/'lng' or
          // 'latitude'/'longitude', and 'timestamp'/'time'/'gpsTime'.
          return points.map(_normalisePoint).toList();
        }
      }

      if (kDebugMode) {
        debugPrint(
          '⚠️ fetchTripHistory: no backend data — '
          'falling back to local trips for $vehicleId',
        );
      }

      // ── Step 2: Local fallback — manual trips only ───────────────────────
      final localTrips = await TripStorageService.loadTrips(vehicleId);
      if (localTrips.isEmpty) return [];

      TripRecord? tripForDate;
      try {
        tripForDate = localTrips.firstWhere(
          (t) =>
              t.startTime.year  == date.year &&
              t.startTime.month == date.month &&
              t.startTime.day   == date.day,
        );
      } catch (_) {
        return [];
      }

      // Build synthetic GPS points from the stored route
      return tripForDate.routePoints.map((p) => {
        'lat':       p['lat'],
        'lng':       p['lng'],
        'latitude':  p['lat'],
        'longitude': p['lng'],
        'timestamp': tripForDate!.startTime.toIso8601String(),
        'speed':     tripForDate.avgSpeedKmh,
        'heading':   0.0,
        'ignition':  true,
      }).toList();

    } catch (e) {
      if (kDebugMode) debugPrint('❌ fetchTripHistory error: $e');
      return [];
    }
  }

  /// Normalises a raw GPS point map so that _JourneyDataService.GpsPoint.fromMap()
  /// can always find lat, lng, speed, timestamp and ignition regardless of the
  /// field names the backend happens to use.
  static Map<String, dynamic> _normalisePoint(Map<String, dynamic> p) {
    final lat = (p['lat'] ?? p['latitude']  ?? p['gpsLat'])  as num?;
    final lng = (p['lng'] ?? p['longitude'] ?? p['gpsLng'])  as num?;
    final spd = (p['speed'] ?? p['spd'] ?? p['Speed'])       as num?;
    final ts  = p['timestamp'] ?? p['time'] ?? p['gpsTime']  ?? p['lastTime'];
    final ign = p['ignition']  ?? p['acc']  ?? true;

    return {
      ...p,                          // keep any extra fields as-is
      'lat':       lat?.toDouble(),
      'lng':       lng?.toDouble(),
      'latitude':  lat?.toDouble(),
      'longitude': lng?.toDouble(),
      'speed':     spd?.toDouble() ?? 0.0,
      'timestamp': ts?.toString()  ?? DateTime.now().toIso8601String(),
      'ignition':  ign,
    };
  }

  // ══════════════════════════════════════════════════════════════════════════
  // LIVE ADDRESS
  // ══════════════════════════════════════════════════════════════════════════
  void updateVehicleLiveAddress(String vehicleId, String address) {
    if (address.trim().isEmpty) return;
    final existing = _vehicles[vehicleId];
    if (existing == null) return;
    if (existing.liveAddress == address) return;

    if (kDebugMode) debugPrint('📍 liveAddress: $vehicleId → $address');

    _vehicles[vehicleId] = existing.copyWith(
      liveAddress:          address,
      formattedLocationStr: address,
    );
    notifyListeners();
  }

  void updateVehicleField(String vehicleId, String field, String value) {
    if (field == 'liveAddress') updateVehicleLiveAddress(vehicleId, value);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // DEVICE INFO
  // ══════════════════════════════════════════════════════════════════════════
  Future<Object?> fetchDeviceInfo(String vehicleId) =>
      ApiService().fetchDeviceInfo(vehicleId);

  Future<DailyAnalytics?> fetchMileageReport(String vehicleId, DateTime date) =>
      ApiService().fetchMileageReport(vehicleId, date);

  // ══════════════════════════════════════════════════════════════════════════
  // PRIVATE HELPERS
  // ══════════════════════════════════════════════════════════════════════════
  static String _extractId(Map<String, dynamic> data) {
    for (final key in const [
      'id', 'vehicleId', 'vehicle_id', '_id', 'imei', 'deviceId',
    ]) {
      final v = data[key]?.toString().trim();
      if (v != null && v.isNotEmpty) return v;
    }
    return '';
  }

  static double? _d(dynamic v, [double? fallback]) {
    if (v == null) return fallback;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? fallback;
  }

  static VehicleStatus? _parseStatus(dynamic v) {
    if (v == null) return null;
    final s = v.toString().toLowerCase();
    if (s.contains('moving'))  return VehicleStatus.moving;
    if (s.contains('idle'))    return VehicleStatus.idle;
    if (s.contains('park'))    return VehicleStatus.parked;
    if (s.contains('offline')) return VehicleStatus.offline;
    return null;
  }

  static bool _isBadAddress(String addr) {
    if (addr.length < 10) return true;
    final a = addr.toLowerCase();
    return a.contains('village') ||
           a.contains('unknown') ||
           a.contains('near')    ||
           a.contains('unnamed') ||
           a == 'n/a'            ||
           a == 'null';
  }

  static String? _resolveAddress(
      Map<String, dynamic> data, VehicleModel existing) {
    if (existing.liveAddress != null &&
        existing.liveAddress!.trim().isNotEmpty) {
      return existing.liveAddress;
    }
    for (final key in const [
      'formattedLocation', 'address', 'location',
      'positionDetail',    'locationName',
    ]) {
      final v = data[key]?.toString().trim();
      if (v != null && v.isNotEmpty && !_isBadAddress(v)) return v;
    }
    final lkl = data['lastKnownLocation'];
    if (lkl is Map) {
      for (final key in const ['address', 'positionDetail', 'location']) {
        final v = lkl[key]?.toString().trim();
        if (v != null && v.isNotEmpty && !_isBadAddress(v)) return v;
      }
    }
    final mem = existing.formattedLocationStr
        ?? existing.location
        ?? existing.lastKnownLocation?.address;
    if (mem != null && mem.isNotEmpty) return mem;

    final lat = _d(data['lat'] ?? data['latitude'], existing.lat);
    final lng = _d(data['lng'] ?? data['longitude'], existing.lng);
    if (lat != null && lng != null && lat != 0.0 && lng != 0.0) {
      return '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
    }
    return null;
  }

  static String? _pickBestAddress({
    required String?      incoming,
    required double?      fallbackLat,
    required double?      fallbackLng,
    required VehicleModel existing,
  }) {
    if (existing.liveAddress != null &&
        existing.liveAddress!.trim().isNotEmpty) return existing.liveAddress;
    if (incoming != null &&
        incoming.isNotEmpty &&
        !_isBadAddress(incoming)) return incoming;
    final mem = existing.formattedLocationStr
        ?? existing.location
        ?? existing.lastKnownLocation?.address;
    if (mem != null && mem.isNotEmpty) return mem;
    final lat = fallbackLat ?? existing.lat;
    final lng = fallbackLng ?? existing.lng;
    if (lat != null && lng != null && lat != 0.0 && lng != 0.0) {
      return '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
    }
    return null;
  }

  Map<String, dynamic> _norm(Map<String, dynamic> d) {
    final lat    = d['lat'] ?? d['latitude'];
    final lng    = d['lng'] ?? d['longitude'];
    final lklRaw = d['lastKnownLocation'];
    Map<String, dynamic>? lkl;
    if (lklRaw is Map<String, dynamic>) {
      lkl = {
        ...lklRaw,
        'latitude':  (lklRaw['latitude']  ?? lklRaw['lat']     as num?)?.toDouble(),
        'longitude': (lklRaw['longitude'] ?? lklRaw['lng']     as num?)?.toDouble(),
        'speed':     (lklRaw['speed']                          as num?)?.toDouble(),
        'heading':   (lklRaw['heading']   ?? lklRaw['course']  as num?)?.toDouble(),
        'altitude':  (lklRaw['altitude']                       as num?)?.toDouble(),
        'voltage':   (lklRaw['voltage']                        as num?)?.toDouble(),
        'odometer':  (lklRaw['odometer']  ?? lklRaw['mileage'] as num?)?.toDouble(),
        'address':   (lklRaw['address']   ?? lklRaw['positionDetail']) as String?,
        'timestamp': (lklRaw['timestamp'] ?? lklRaw['lastTime'])       as String?,
      };
    }

    return {
      ...d,
      'id':                _extractId(d),
      'lat':               lat,
      'lng':               lng,
      'latitude':          lat,
      'longitude':         lng,
      'driverName':        d['driverName']  ?? d['pocName'],
      'driverPhone':       d['driverPhone'] ?? d['pocContact'],
      'timestamp':         d['timestamp']   ?? d['lastUpdate'],
      'gps':               d['gps']         ?? d['gpsSignal'] ?? true,
      'gpsSignal':         d['gps']         ?? d['gpsSignal'] ?? true,
      'isOnline':          d['isOnline']    ?? false,
      'lastOnlineAt':      d['lastOnlineAt'],
      'offlineDuration':   d['offlineDuration'],
      'formattedLocation': d['formattedLocation']
                        ?? d['address']
                        ?? d['positionDetail']
                        ?? d['location'],
      'location':          d['location'] ?? d['address'],
      'lastKnownLocation': lkl,
    };
  }

  // ── Haversine (self-contained) ─────────────────────────────────────────────
  static double _haversineMetres(
      double lat1, double lng1, double lat2, double lng2) {
    const r    = 6371000.0;
    final dLat = _rad(lat2 - lat1);
    final dLng = _rad(lng2 - lng1);
    final a = (_sin(dLat / 2) * _sin(dLat / 2)) +
        _cos(_rad(lat1)) * _cos(_rad(lat2)) *
            (_sin(dLng / 2) * _sin(dLng / 2));
    return r * 2 * _atan2(a);
  }

  static double _rad(double deg) => deg * 3.141592653589793 / 180.0;
  static double _sin(double x) => x - (x * x * x) / 6 + (x * x * x * x * x) / 120;
  static double _cos(double x) => 1 - (x * x) / 2 + (x * x * x * x) / 24;

  static double _atan2(double a) {
    final sqrtA    = _mySqrt(a);
    final sqrtOneA = _mySqrt(1 - a);
    return _myAtan2(sqrtA, sqrtOneA);
  }

  static double _mySqrt(double x) {
    if (x <= 0) return 0;
    double r = x;
    for (int i = 0; i < 20; i++) r = (r + x / r) / 2;
    return r;
  }

  static double _myAtan2(double y, double x) {
    if (x == 0) return y >= 0 ? 1.5707963 : -1.5707963;
    final r = y / (x.abs() + y);
    final a = 3.141592653589793 / 4 * r;
    return x < 0
        ? (y >= 0 ? 3.141592653589793 : -3.141592653589793) - a
        : a;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // DISPOSE
  // ══════════════════════════════════════════════════════════════════════════
  @override
  void dispose() {
    _alertEngine.dispose();
    _geofenceService.dispose();
    _commandService.dispose();
    _refreshTimer?.cancel();
    _alertStatsTimer?.cancel();
    _analyticsTimer?.cancel();
    SocketService().disconnect();
    super.dispose();
  }

  void addOrUpdateGeofence(GeofenceModel fence) {}
}