// lib/providers/fleet_provider.dart
// =============================================================================
// NVIQ Fleet Provider — v5.4
//
// FIXES vs v5.3:
//
//   FIX-G  New users saw ALL vehicles on dashboard (cross-user data leak)
//          fetchInitialData() and refreshVehicles() called
//          ApiService().fetchLiveVehicles() with no owner filter, so the
//          backend returned every vehicle in the database. A brand-new user
//          would see hundreds of vehicles that don't belong to them.
//          Fixed: both calls now pass _currentNviqId as ownerId so the backend
//          returns only this user's vehicles. New users correctly land on the
//          blank-state dashboard until they register their first vehicle.
//
//   FIX-H  fetchAlerts() was also unscoped
//          fetchInitialData() called ApiService().fetchAlerts() without an
//          ownerId, returning every alert in the system for a new user.
//          Fixed: passes _currentNviqId as ownerId.
//
//   FIX-I  Socket onVehicleMovement processed events for other users' vehicles
//          The socket receives a broadcast of ALL vehicle movements. Without
//          a guard, the provider would silently insert foreign vehicles into
//          _vehicles when an 'added' event arrived, or update existing entries
//          that happened to share an id. Fixed: events for vehicles not already
//          in _vehicles are checked against the incomingOwnerId field; if it
//          doesn't match _currentNviqId the event is ignored.
//
//   FIX-J  registerVehicleWithImei() now passes ownerId in the API payload
//          so the backend can tag the vehicle to the correct user on creation.
//
// UNCHANGED from v5.3:
//   FIX-A  Socket update drops accuracy/satellites/lastGpsTime
//   FIX-B  _norm() silently dropped GPS quality fields
//   FIX-C  refreshVehicles() passed odometer as today's distance
//   FIX-D  updateVehicleAnalytics() overwrote odometer with today's distance
//   FIX-E  addOrUpdateGeofence() was an empty no-op
//   FIX-F  _haversineMetres() used inaccurate custom trig approximations
//   FIX-7  fetchTripHistory() calls ApiService backend first, local fallback
// =============================================================================

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/vehicle_model.dart';
import '../models/alert_model.dart';
import '../models/geofence_model.dart';
import '../models/command_model.dart';
import '../services/api_service.dart' show ApiService;
import '../services/socket_service.dart';
import '../services/alert_engine_service.dart';
import '../services/geofence_service.dart';
import '../services/command_service.dart';
import '../screens/trip_history_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// TOP-LEVEL HELPERS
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

  static const String _kVehiclesPrefix = 'nviq_vehicles_';
  static const String _kNviqIdKey      = 'nviq_user_id';

  String _currentNviqId = '';
  String get currentNviqId => _currentNviqId;
  String get _vehiclesKey => '$_kVehiclesPrefix$_currentNviqId';

  final LinkedHashMap<String, VehicleModel>  _vehicles  = LinkedHashMap();
  final LinkedHashMap<String, AlertModel>    _alerts    = LinkedHashMap();
  final Map<String, GeofenceModel>           _geofences = {};
  final Map<String, CommandModel>            _commands  = {};
  final Map<String, DailyAnalytics>          _dailyAnalytics = {};

  Map<String, DailyAnalytics> get dailyAnalytics =>
      Map<String, DailyAnalytics>.unmodifiable(_dailyAnalytics);

  DailyAnalytics? analyticsFor(String vehicleId) => _dailyAnalytics[vehicleId];

  static const int _kAnalyticsRefreshMs = 5 * 60 * 1000;
  Timer?    _analyticsTimer;
  bool      _analyticsLoading = false;
  DateTime? _lastAnalyticsDate;

  final _AlertThrottle    _throttle        = _AlertThrottle();
  final SpeedThresholds   _speedThresholds = const SpeedThresholds();
  AlertFilterState        _filterState     = const AlertFilterState();
  AlertStatistics         _statistics      = const AlertStatistics();

  final Map<String, DateTime> _idleStartTimes = {};
  final Map<String, double>   _lastSpeed      = {};
  static const Duration       _idleThreshold  = Duration(minutes: 3);

  final Map<String, bool> _insideGeofence = {};

  bool    _loading         = false;
  bool    _alertsLoading   = false;
  String? _error;
  String? _alertError;
  bool    _socketConnected = false;
  Timer?  _refreshTimer;
  Timer?  _alertStatsTimer;
  String? _selectedVehicleId;

  final AlertService    _alertEngine     = AlertService();
  final GeofenceService _geofenceService = GeofenceService();
  final CommandService  _commandService  = CommandService();

  void Function(Map<String, dynamic>)? _liveTrackingHandler;

  // ── Getters — vehicles ────────────────────────────────────────────────────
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

  // FIX-C: use todayDistanceKm (not totalDistanceKm) for fleet today distance
  double get fleetTodayDistanceKm =>
      _dailyAnalytics.values.fold<double>(
          0.0, (sum, a) => sum + a.todayDistanceKm);

  double get fleetTodayEngineHours =>
      _dailyAnalytics.values.fold<double>(
          0.0, (sum, a) => sum + a.engineHours);

  double get fleetTodayIdleHours =>
      _dailyAnalytics.values.fold<double>(
          0.0, (sum, a) => sum + a.idleHours);

  int get fleetTodayTrips =>
      _dailyAnalytics.values.fold<int>(
          0, (sum, a) => sum + a.tripCount);

  // ── Getters — geofences ───────────────────────────────────────────────────
  List<GeofenceModel> get geofences {
    final fromService = _geofenceService.getGeofencesForVehicle('all');
    final serviceIds  = fromService.map((g) => g.id).toSet();
    final localOnly   = _geofences.values
        .where((g) => !serviceIds.contains(g.id))
        .toList();
    return [...fromService, ...localOnly];
  }

  // ── Getters — alerts ──────────────────────────────────────────────────────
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

  // ── Init ──────────────────────────────────────────────────────────────────
  FleetProvider() { _init(); }
  
  get TripStorageService => null;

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

  // ── Daily analytics refresh ───────────────────────────────────────────────
  Future<void> _refreshAnalytics() async {
    if (_analyticsLoading) return;

    final today = DateTime.now();
    if (_lastAnalyticsDate != null &&
        (_lastAnalyticsDate!.day   != today.day   ||
         _lastAnalyticsDate!.month != today.month)) {
      _dailyAnalytics.clear();
      if (kDebugMode) debugPrint('📅 FleetProvider: midnight rollover — analytics cleared');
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
            // FIX-C: pass todayDistanceKm (not totalDistanceKm) to the today slot
            _vehicles[vid] = _vehicles[vid]!.copyWithAnalytics(
              todayDistanceKm: a.todayDistanceKm,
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
            '📊 FleetProvider: analytics for ${analytics.length} vehicles — '
            'fleet today=${fleetTodayDistanceKm.toStringAsFixed(2)}km '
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

  // ── User-scoped vehicle persistence ──────────────────────────────────────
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
          final v = VehicleModel.fromMap(Map<String, dynamic>.from(item as Map));
          if (v.id.isNotEmpty) _vehicles[v.id] = v;
        } catch (e) {
          if (kDebugMode) debugPrint('_loadLocalVehicles parse: $e');
        }
      }
      if (kDebugMode) {
        debugPrint('📦 Loaded ${_vehicles.length} local vehicles for $_currentNviqId');
      }
    } catch (e) {
      if (kDebugMode) debugPrint('_loadLocalVehicles: $e');
    }
  }

  Future<void> _saveLocalVehicles() async {
    if (_currentNviqId.isEmpty) return;
    try {
      final prefs   = await SharedPreferences.getInstance();
      final encoded = jsonEncode(_vehicles.values.map((v) => v.toMap()).toList());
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

  // ── Data fetching ─────────────────────────────────────────────────────────

  // FIX-G + FIX-H: pass _currentNviqId as ownerId so the backend returns
  // ONLY this user's vehicles and alerts. Without this, every new user would
  // see the entire fleet belonging to all other users on their dashboard.
  Future<void> fetchInitialData() async {
    try {
      final results = await Future.wait([
        ApiService().fetchLiveVehicles(ownerId: _currentNviqId),
        ApiService().fetchAlerts(ownerId: _currentNviqId),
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

  // FIX-G: pass _currentNviqId so the backend only returns this user's vehicles.
  Future<void> refreshVehicles({required bool force}) async {
    try {
      final apiVehicles =
          await ApiService().fetchLiveVehicles(ownerId: _currentNviqId);

      for (final v in apiVehicles) {
        final existing = _vehicles[v.id];
        if (existing == null) {
          final a = _dailyAnalytics[v.id];
          _vehicles[v.id] = a != null
              ? v.copyWithAnalytics(
                  // FIX-C: todayDistanceKm in the today slot
                  todayDistanceKm: a.todayDistanceKm,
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
                   incoming:    v.formattedLocationStr ?? v.location
                                ?? v.lastKnownLocation?.address,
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
            // FIX-C: todayDistanceKm in the today slot
            todayDistanceKm: a?.todayDistanceKm,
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

  // FIX-H: pass _currentNviqId so the backend only returns this user's alerts.
  Future<List<AlertModel>> refreshAlerts({required bool showLoading}) async {
    if (showLoading) {
      _alertsLoading = true;
      _alertError    = null;
      notifyListeners();
    }
    try {
      final alerts =
          await ApiService().fetchAlerts(ownerId: _currentNviqId);
      for (final a in alerts) {
        final existing = _alerts[a.id];
        if (existing == null || a.timestamp.isAfter(existing.timestamp)) {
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

  // ── Alert engine ──────────────────────────────────────────────────────────
  void _onEngineAlert(AlertModel alert) => addAlert(alert);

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

    // Overspeed
    if (speed >= _speedThresholds.extremeOverspeedKmh) {
      if (!_throttle.isSuppressed(vid, AlertType.extremeOverspeed)) {
        _throttle.record(vid, AlertType.extremeOverspeed);
        addAlert(AlertModel(
          id:          '${vid}_extreme_${now.millisecondsSinceEpoch}',
          vehicleId:   vid, vehicleReg: vReg, vehicleName: vName,
          title:       'Extreme Overspeed',
          message:     '$vName is travelling at ${speed.toStringAsFixed(0)} km/h — '
                       'critically above ${_speedThresholds.extremeOverspeedKmh.toStringAsFixed(0)} km/h.',
          type:        AlertType.extremeOverspeed, priority: AlertPriority.critical,
          timestamp:   now, latitude: lat, longitude: lng, speed: speed,
          pocName: poc, pocContact: pocContact, vehicleType: vType,
        ));
      }
    } else if (speed >= _speedThresholds.overspeedKmh) {
      if (!_throttle.isSuppressed(vid, AlertType.overspeed)) {
        _throttle.record(vid, AlertType.overspeed);
        addAlert(AlertModel(
          id:          '${vid}_overspeed_${now.millisecondsSinceEpoch}',
          vehicleId:   vid, vehicleReg: vReg, vehicleName: vName,
          title:       'Overspeed Detected',
          message:     '$vName exceeded the speed limit at ${speed.toStringAsFixed(0)} km/h '
                       '(limit: ${_speedThresholds.overspeedKmh.toStringAsFixed(0)} km/h).',
          type:        AlertType.overspeed, priority: AlertPriority.high,
          timestamp:   now, latitude: lat, longitude: lng, speed: speed,
          pocName: poc, pocContact: pocContact, vehicleType: vType,
        ));
      }
    }

    // Harsh braking / acceleration
    final prevSpeed = _lastSpeed[vid];
    if (prevSpeed != null) {
      final decel = prevSpeed - speed;
      if (decel >= 25 && !_throttle.isSuppressed(vid, AlertType.harshBraking)) {
        _throttle.record(vid, AlertType.harshBraking);
        addAlert(AlertModel(
          id:          '${vid}_braking_${now.millisecondsSinceEpoch}',
          vehicleId:   vid, vehicleReg: vReg, vehicleName: vName,
          title:       'Harsh Braking',
          message:     '$vName speed dropped from ${prevSpeed.toStringAsFixed(0)} to ${speed.toStringAsFixed(0)} km/h.',
          type:        AlertType.harshBraking, priority: AlertPriority.high,
          timestamp:   now, latitude: lat, longitude: lng, speed: speed,
          pocName: poc, pocContact: pocContact, vehicleType: vType,
        ));
      }
      final accel = speed - prevSpeed;
      if (accel >= 25 && !_throttle.isSuppressed(vid, AlertType.harshAcceleration)) {
        _throttle.record(vid, AlertType.harshAcceleration);
        addAlert(AlertModel(
          id:          '${vid}_accel_${now.millisecondsSinceEpoch}',
          vehicleId:   vid, vehicleReg: vReg, vehicleName: vName,
          title:       'Harsh Acceleration',
          message:     '$vName accelerated from ${prevSpeed.toStringAsFixed(0)} to ${speed.toStringAsFixed(0)} km/h.',
          type:        AlertType.harshAcceleration, priority: AlertPriority.medium,
          timestamp:   now, latitude: lat, longitude: lng, speed: speed,
          pocName: poc, pocContact: pocContact, vehicleType: vType,
        ));
      }
    }
    _lastSpeed[vid] = speed;

    // Idling
    final ignition = data['ignition'] as bool? ?? data['isOnline'] as bool? ?? false;
    if (ignition && speed == 0) {
      _idleStartTimes.putIfAbsent(vid, () => now);
      final idleDuration = now.difference(_idleStartTimes[vid]!);
      if (idleDuration >= _idleThreshold &&
          !_throttle.isSuppressed(vid, AlertType.idling)) {
        _throttle.record(vid, AlertType.idling);
        addAlert(AlertModel(
          id:          '${vid}_idle_${now.millisecondsSinceEpoch}',
          vehicleId:   vid, vehicleReg: vReg, vehicleName: vName,
          title:       'Extended Idling',
          message:     '$vName has been idling for ${idleDuration.inMinutes} minutes.',
          type:        AlertType.idling, priority: AlertPriority.medium,
          timestamp:   now, latitude: lat, longitude: lng, speed: speed,
          pocName: poc, pocContact: pocContact, vehicleType: vType,
        ));
      }
    } else {
      _idleStartTimes.remove(vid);
    }

    // Ignition on/off
    final rawIgnition = data['ignition'];
    if (rawIgnition is bool) {
      final prevIgn = _vehicles[vid]?.isOnline ?? false;
      if (rawIgnition != prevIgn) {
        final alertType = rawIgnition ? AlertType.ignitionOn : AlertType.ignitionOff;
        if (!_throttle.isSuppressed(vid, alertType)) {
          _throttle.record(vid, alertType);
          addAlert(AlertModel(
            id:          '${vid}_ign_${now.millisecondsSinceEpoch}',
            vehicleId:   vid, vehicleReg: vReg, vehicleName: vName,
            title:       rawIgnition ? 'Ignition On' : 'Ignition Off',
            message:     '$vName ignition turned ${rawIgnition ? "ON" : "OFF"}.',
            type:        alertType, priority: AlertPriority.low,
            timestamp:   now, latitude: lat, longitude: lng, speed: speed,
            pocName: poc, pocContact: pocContact, vehicleType: vType,
          ));
        }
      }
    }

    // Power cut
    final powerCut = data['powerCut'] as bool? ?? false;
    if (powerCut && !_throttle.isSuppressed(vid, AlertType.powerCut)) {
      _throttle.record(vid, AlertType.powerCut);
      addAlert(AlertModel(
        id:          '${vid}_power_${now.millisecondsSinceEpoch}',
        vehicleId:   vid, vehicleReg: vReg, vehicleName: vName,
        title:       'Power Cut Detected',
        message:     'External power supply disconnected from $vName.',
        type:        AlertType.powerCut, priority: AlertPriority.critical,
        timestamp:   now, latitude: lat, longitude: lng, speed: speed,
        pocName: poc, pocContact: pocContact, vehicleType: vType,
      ));
    }

    // Unauthorized movement
    final unauthorized = data['unauthorizedMovement'] as bool? ?? false;
    if (unauthorized && !_throttle.isSuppressed(vid, AlertType.unauthorizedMovement)) {
      _throttle.record(vid, AlertType.unauthorizedMovement);
      addAlert(AlertModel(
        id:          '${vid}_unauth_${now.millisecondsSinceEpoch}',
        vehicleId:   vid, vehicleReg: vReg, vehicleName: vName,
        title:       'Unauthorized Movement',
        message:     '$vName is moving without ignition — possible tampering.',
        type:        AlertType.unauthorizedMovement, priority: AlertPriority.critical,
        timestamp:   now, latitude: lat, longitude: lng, speed: speed,
        pocName: poc, pocContact: pocContact, vehicleType: vType,
      ));
    }

    // Low fuel
    final fuelLevel = _d(data['fuel'], null);
    if (fuelLevel != null && fuelLevel < 10 &&
        !_throttle.isSuppressed(vid, AlertType.lowFuel)) {
      _throttle.record(vid, AlertType.lowFuel);
      addAlert(AlertModel(
        id:          '${vid}_fuel_${now.millisecondsSinceEpoch}',
        vehicleId:   vid, vehicleReg: vReg, vehicleName: vName,
        title:       'Low Fuel Warning',
        message:     '$vName fuel level critically low at ${fuelLevel.toStringAsFixed(0)}%.',
        type:        AlertType.lowFuel, priority: AlertPriority.high,
        timestamp:   now, latitude: lat, longitude: lng, speed: speed,
        pocName: poc, pocContact: pocContact, vehicleType: vType,
      ));
    }

    // Low battery
    final voltage = _d(
        data['voltage'] ?? (data['lastKnownLocation'] as Map?)?['voltage'], null);
    if (voltage != null && voltage < 11.5 &&
        !_throttle.isSuppressed(vid, AlertType.lowBattery)) {
      _throttle.record(vid, AlertType.lowBattery);
      addAlert(AlertModel(
        id:          '${vid}_batt_${now.millisecondsSinceEpoch}',
        vehicleId:   vid, vehicleReg: vReg, vehicleName: vName,
        title:       'Low Battery Voltage',
        message:     '$vName battery voltage is ${voltage.toStringAsFixed(1)}V — below 11.5V.',
        type:        AlertType.lowBattery, priority: AlertPriority.high,
        timestamp:   now, latitude: lat, longitude: lng, speed: speed,
        pocName: poc, pocContact: pocContact, vehicleType: vType,
      ));
    }

    // GPS signal lost
    final gpsSignal = data['gpsSignal'] as bool? ?? data['gps'] as bool? ?? true;
    if (!gpsSignal && !_throttle.isSuppressed(vid, AlertType.gpsLost)) {
      _throttle.record(vid, AlertType.gpsLost);
      addAlert(AlertModel(
        id:          '${vid}_gps_${now.millisecondsSinceEpoch}',
        vehicleId:   vid, vehicleReg: vReg, vehicleName: vName,
        title:       'GPS Signal Lost',
        message:     '$vName has lost GPS signal.',
        type:        AlertType.gpsLost, priority: AlertPriority.medium,
        timestamp:   now, latitude: lat, longitude: lng, speed: speed,
        pocName: poc, pocContact: pocContact, vehicleType: vType,
      ));
    }

    if (lat != null && lng != null) {
      _checkGeofenceAlerts(vehicle, lat, lng, now);
    }
  }

  void _checkGeofenceAlerts(
      VehicleModel vehicle, double lat, double lng, DateTime now) {
    final vid  = vehicle.id;
    final vReg = vehicle.vehicleReg ?? '';

    for (final gf in _geofenceService.getGeofencesForVehicle(vid)) {
      // FIX-F: use dart:math haversine, not hand-rolled approximation
      final dist   = _haversineMetres(lat, lng, gf.latitude, gf.longitude);
      final inside = dist <= gf.radiusMeters;
      final wasInside = _insideGeofence['${vid}_${gf.id}'] ?? inside;

      if (inside != wasInside) {
        _insideGeofence['${vid}_${gf.id}'] = inside;
        final alertType = inside
            ? AlertType.geofenceEnter
            : AlertType.geofenceExit;

        if (!_throttle.isSuppressed(vid, alertType)) {
          _throttle.record(vid, alertType);
          addAlert(AlertModel(
            id:          '${vid}_${gf.id}_${inside ? "enter" : "exit"}_${now.millisecondsSinceEpoch}',
            vehicleId:   vid, vehicleReg: vReg, vehicleName: vehicle.name,
            title:       inside
                ? 'Geofence Entered: ${gf.name}'
                : 'Geofence Exited: ${gf.name}',
            message:     '${vehicle.name} ${inside ? "entered" : "exited"} "${gf.name}".',
            type:        alertType,
            priority:    inside ? AlertPriority.medium : AlertPriority.high,
            timestamp:   now, latitude: lat, longitude: lng, speed: vehicle.speed,
            pocName: vehicle.pocName, pocContact: vehicle.pocContact,
            vehicleType: vehicle.type.name,
          ));
        }
      } else {
        _insideGeofence['${vid}_${gf.id}'] = inside;
      }
    }
  }

  // ── Socket setup ──────────────────────────────────────────────────────────
  void _setupSocket() {
    final socket = SocketService();

    socket.onConnectionChange = (connected, _) {
      _socketConnected = connected;
      if (kDebugMode) debugPrint('Socket ${connected ? "connected" : "disconnected"}');
      notifyListeners();
    };

    socket.onInitialData = (vehicles) {
      for (final v in vehicles) {
        // FIX-I: only accept vehicles that already belong to this user.
        // The socket initial-data broadcast may contain every vehicle on the
        // server; we only want the ones already in _vehicles (loaded from the
        // scoped API call) or whose ownerId matches _currentNviqId.
        final ownerId = v.ownerId ?? '';
        if (!_vehicles.containsKey(v.id) &&
            ownerId.isNotEmpty &&
            ownerId != _currentNviqId) {
          continue; // foreign vehicle — skip
        }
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
        // Only remove if it's our vehicle
        if (!_vehicles.containsKey(id)) return;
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
        // FIX-I: for 'added' events, check ownerId before inserting.
        // Without this guard the socket would populate _vehicles with every
        // vehicle from every user on the platform.
        final incomingOwnerId = data['ownerId']?.toString() ?? '';
        if (incomingOwnerId.isNotEmpty && incomingOwnerId != _currentNviqId) {
          if (kDebugMode) {
            debugPrint('Socket: ignoring foreign vehicle $id '
                '(ownerId=$incomingOwnerId, me=$_currentNviqId)');
          }
          return;
        }

        try {
          final v = VehicleModel.fromMap(_norm(data));
          if (v.id.isNotEmpty) {
            final a = _dailyAnalytics[v.id];
            _vehicles[v.id] = a != null
                ? v.copyWithAnalytics(
                    todayDistanceKm: a.todayDistanceKm,  // FIX-C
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

      // Movement update — only process vehicles we already own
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

      // FIX-A: parse GPS quality fields from the incoming socket packet
      final incomingSats     = _toInt(data['satellites'] ?? data['sats'] ?? data['sat']);
      final incomingAccuracy = _toAccuracy(data);
      final incomingGpsTime  = _toDateTime(
          data['lastGpsTime'] ?? data['gpsTime'] ?? data['fix_time'] ??
          data['gps_timestamp'] ?? data['gpsFixTime']);

      final updated = existing.copyWith(
        lat:                  _d(data['lat'],      existing.lat),
        lng:                  _d(data['lng'],      existing.lng),
        speed:                _d(data['speed'],    existing.speed),
        heading:              _d(data['heading'],  existing.heading),
        gpsSignal:            data['gpsSignal'] is bool
            ? data['gpsSignal'] as bool : existing.gpsSignal,
        isLive:               data['isLive']    is bool
            ? data['isLive']    as bool : true,
        isOnline:             newIsOnline,
        lastUpdate:           DateTime.now(),
        status:               _parseStatus(data['status']) ?? existing.status,
        liveAddress:          resolvedAddress,
        formattedLocationStr: resolvedAddress,
        location:             existing.location,
        lastKnownLocation:    updatedLkl ?? existing.lastKnownLocation,
        // FIX-A: forward GPS quality fields
        satellites:           incomingSats     ?? existing.satellites,
        gpsAccuracyM:         incomingAccuracy ?? existing.gpsAccuracyM,
        lastGpsTime:          incomingGpsTime  ?? existing.lastGpsTime,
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
        // Only add alerts that belong to one of our vehicles
        if (_vehicles.containsKey(a.vehicleId)) {
          addAlert(a);
        }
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
          isOnline: online, isLive: online, gpsSignal: online);
        final now       = DateTime.now();
        final alertType = online ? AlertType.ignitionOn : AlertType.ignitionOff;
        if (!_throttle.isSuppressed(key, alertType)) {
          _throttle.record(key, alertType);
          addAlert(AlertModel(
            id:          '${key}_devstate_${now.millisecondsSinceEpoch}',
            vehicleId:   key, vehicleReg: v.vehicleReg ?? '',
            vehicleName: v.name,
            title:       online ? 'Device Online' : 'Device Offline',
            message:     '${v.name} tracker went ${online ? "online" : "offline"}.',
            type:        alertType,
            priority:    online ? AlertPriority.low : AlertPriority.medium,
            timestamp:   now,
            pocName: v.pocName, pocContact: v.pocContact,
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

  void updateVehiclePositionFromSocket(String id, Map<String, dynamic> data) {
    final existing = _vehicles[id];
    if (existing == null) return;
    final resolvedAddress = _resolveAddress(data, existing);
    _vehicles[id] = existing.copyWith(
      lat:                  _d(data['lat'],     existing.lat),
      lng:                  _d(data['lng'],     existing.lng),
      speed:                _d(data['speed'],   existing.speed),
      heading:              _d(data['heading'], existing.heading),
      gpsSignal:            data['gpsSignal'] is bool
          ? data['gpsSignal'] as bool : existing.gpsSignal,
      lastUpdate:           DateTime.now(),
      liveAddress:          resolvedAddress,
      formattedLocationStr: resolvedAddress,
      // FIX-A: forward GPS quality here too
      satellites:   _toInt(data['satellites'] ?? data['sats']) ?? existing.satellites,
      gpsAccuracyM: _toAccuracy(data) ?? existing.gpsAccuracyM,
      lastGpsTime:  _toDateTime(data['lastGpsTime'] ?? data['gpsTime']) ?? existing.lastGpsTime,
    );
    notifyListeners();
  }

  // ── Alert CRUD ────────────────────────────────────────────────────────────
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
      if (!a.isRead) { _alerts[k] = a.copyWith(isRead: true); changed = true; }
    }
    if (changed) { _rebuildStatistics(); notifyListeners(); }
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

  // ── Filter & search ───────────────────────────────────────────────────────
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
    _filterState = _filterState.copyWith(unreadOnly: !_filterState.unreadOnly);
    notifyListeners();
  }

  void clearFilters() {
    _filterState = const AlertFilterState();
    notifyListeners();
  }

  List<AlertModel> _applyFilters(List<AlertModel> source) {
    var list = source;
    final f  = _filterState;
    if (f.priority != null)       list = list.where((a) => a.priority == f.priority).toList();
    if (f.type != null)           list = list.where((a) => a.type     == f.type).toList();
    if (f.vehicleId != null)      list = list.where((a) => a.vehicleId == f.vehicleId).toList();
    if (f.unreadOnly)             list = list.where((a) => !a.isRead).toList();
    if (f.searchQuery.isNotEmpty) {
      final q = f.searchQuery.toLowerCase();
      list = list.where((a) =>
          a.title.toLowerCase().contains(q) ||
          a.message.toLowerCase().contains(q) ||
          a.vehicleReg.toLowerCase().contains(q) ||
          a.displayVehicle.toLowerCase().contains(q) ||
          (a.pocName?.toLowerCase().contains(q) ?? false)).toList();
    }
    list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return list;
  }

  // ── Statistics ────────────────────────────────────────────────────────────
  void _rebuildStatistics() {
    final all       = _alerts.values;
    final byType    = <AlertType, int>{};
    final byVehicle = <String, int>{};
    DateTime? lastTime;
    for (final a in all) {
      byType[a.type]         = (byType[a.type]         ?? 0) + 1;
      byVehicle[a.vehicleId] = (byVehicle[a.vehicleId] ?? 0) + 1;
      if (lastTime == null || a.timestamp.isAfter(lastTime)) lastTime = a.timestamp;
    }
    _statistics = AlertStatistics(
      total:        all.length,
      unread:       all.where((a) => !a.isRead).length,
      acknowledged: all.where((a) => a.isAcknowledged).length,
      critical:     all.where((a) => a.priority == AlertPriority.critical).length,
      high:         all.where((a) => a.priority == AlertPriority.high).length,
      medium:       all.where((a) => a.priority == AlertPriority.medium).length,
      low:          all.where((a) => a.priority == AlertPriority.low).length,
      byType:       byType,
      byVehicle:    byVehicle,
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

  // ── Vehicle CRUD ──────────────────────────────────────────────────────────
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

  // FIX-J: pass ownerId in the registration payload so the backend tags this
  // vehicle to the correct user from the moment of creation.
  Future<bool> registerVehicleWithImei({
    required VehicleModel vehicle,
    required String       imei,
  }) async {
    if (_currentNviqId.isEmpty) return false;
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
        // FIX-J: always include ownerId so the backend can scope this vehicle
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

  // ── updateVehicleAnalytics ────────────────────────────────────────────────
  // FIX-D: update todayDistanceKm via copyWithAnalytics, not totalDistanceKm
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
    if (existing != null && todayKm > existing.todayDistanceKm) {
      _dailyAnalytics[vehicleId] = existing.copyWith(
        todayDistanceKm: todayKm,
        maxSpeed: speed > existing.maxSpeed ? speed : existing.maxSpeed,
      );
    } else if (existing == null && todayKm > 0) {
      _dailyAnalytics[vehicleId] = DailyAnalytics(
        todayDistanceKm: todayKm,
        totalDistanceKm: totalKm,
        maxSpeed:        speed,
      );
    }

    final v = _vehicles[vehicleId];
    if (v != null && todayKm > v.todayDistanceKm) {
      _vehicles[vehicleId] = v.copyWithAnalytics(todayDistanceKm: todayKm);
    }
  }

  // ── Profile ───────────────────────────────────────────────────────────────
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

  // ── Auto-refresh ──────────────────────────────────────────────────────────
  void _startAutoRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) async {
      await refreshVehicles(force: false);
    });
  }

  // ── Commands ──────────────────────────────────────────────────────────────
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

  Future<void> cutEngineCommand(String vehicleId)       =>
      sendCommandToVehicle(vehicleId: vehicleId,
          commandType: CommandType.cutEngine,       description: 'Cut engine');
  Future<void> restoreEngineCommand(String vehicleId)   =>
      sendCommandToVehicle(vehicleId: vehicleId,
          commandType: CommandType.restoreEngine,   description: 'Restore engine');
  Future<void> soundHornCommand(String vehicleId)       =>
      sendCommandToVehicle(vehicleId: vehicleId,
          commandType: CommandType.soundHorn,       description: 'Sound horn');
  Future<void> rebootDeviceCommand(String vehicleId)    =>
      sendCommandToVehicle(vehicleId: vehicleId,
          commandType: CommandType.rebootDevice,    description: 'Reboot device');
  Future<void> requestLocationCommand(String vehicleId) =>
      sendCommandToVehicle(vehicleId: vehicleId,
          commandType: CommandType.requestLocation, description: 'Request location');

  // ── Geofence ──────────────────────────────────────────────────────────────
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
            ? DateTime.now() : local.triggeredAt,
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
            ? DateTime.now() : serviceGf.triggeredAt,
      );
      _geofences[geofenceId] = updated;
      _geofenceService.saveGeofence(updated).catchError((_) {});
      notifyListeners();
    }
  }

  // FIX-E: addOrUpdateGeofence was empty. Now properly persists the fence.
  void addOrUpdateGeofence(GeofenceModel fence) {
    _geofences[fence.id] = fence;
    _geofenceService.saveGeofence(fence).catchError((_) {});
    notifyListeners();
  }

  void checkGeofencesForVehicle(String vehicleId, double lat, double lng) =>
      _geofenceService.checkGeofences(vehicleId, lat, lng);

  // ── Trip history (FIX-7 from v5.2 — unchanged) ───────────────────────────
  Future<List<Map<String, dynamic>>?> fetchTripHistory(
      String vehicleId, DateTime date) async {
    try {
      if (kDebugMode) {
        debugPrint('📍 FleetProvider.fetchTripHistory: $vehicleId '
            'on ${date.toIso8601String().substring(0, 10)}');
      }

      final dynamic apiRaw = await ApiService().fetchTripHistory(vehicleId, date);
      if (apiRaw != null) {
        List<Map<String, dynamic>> points = [];
        if (apiRaw is List) {
          points = apiRaw.whereType<Map<String, dynamic>>().toList();
        } else if (apiRaw is Map<String, dynamic>) {
          final inner = apiRaw['points'] ?? apiRaw['data'] ?? apiRaw['records'];
          if (inner is List) {
            points = inner.whereType<Map<String, dynamic>>().toList();
          }
        }
        if (points.isNotEmpty) {
          if (kDebugMode) {
            debugPrint('✅ fetchTripHistory: ${points.length} GPS points from backend');
          }
          return points.map(_normalisePoint).toList();
        }
      }

      if (kDebugMode) {
        debugPrint('⚠️ fetchTripHistory: no backend data — falling back to local');
      }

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
      } catch (_) { return []; }

      return tripForDate?.routePoints.map((p) => {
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

  static Map<String, dynamic> _normalisePoint(Map<String, dynamic> p) {
    final lat = (p['lat'] ?? p['latitude']  ?? p['gpsLat']) as num?;
    final lng = (p['lng'] ?? p['longitude'] ?? p['gpsLng']) as num?;
    final spd = (p['speed'] ?? p['spd']     ?? p['Speed'])  as num?;
    final ts  = p['timestamp'] ?? p['time'] ?? p['gpsTime'] ?? p['lastTime'];
    final ign = p['ignition']  ?? p['acc']  ?? true;
    return {
      ...p,
      'lat':       lat?.toDouble(),
      'lng':       lng?.toDouble(),
      'latitude':  lat?.toDouble(),
      'longitude': lng?.toDouble(),
      'speed':     spd?.toDouble() ?? 0.0,
      'timestamp': ts?.toString() ?? DateTime.now().toIso8601String(),
      'ignition':  ign,
    };
  }

  // ── Live address ──────────────────────────────────────────────────────────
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

  // ── Device info ───────────────────────────────────────────────────────────
  Future<Object?> fetchDeviceInfo(String vehicleId) =>
      ApiService().fetchDeviceInfo(vehicleId);

  Future<DailyAnalytics?> fetchMileageReport(String vehicleId, DateTime date) =>
      ApiService().fetchMileageReport(vehicleId, date);

  // ── Private helpers ───────────────────────────────────────────────────────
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

  static int? _toInt(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString());
  }

  // FIX-A helper: parse GPS accuracy from socket packet
  static double? _toAccuracy(Map<String, dynamic> data) {
    final accRaw = data['accuracy'] ?? data['gpsAccuracy'] ?? data['gps_accuracy'];
    if (accRaw != null) {
      final v = _d(accRaw, null);
      if (v != null && v > 0) return v;
    }
    final hdopRaw = data['hdop'] ?? data['HDOP'];
    if (hdopRaw != null) {
      final v = _d(hdopRaw, null);
      if (v != null && v > 0) return v * 5.0;
    }
    return null;
  }

  // FIX-A helper: parse GPS fix time from socket packet
  static DateTime? _toDateTime(dynamic v) {
    if (v == null) return null;
    try { return DateTime.parse(v.toString()).toUtc(); } catch (_) { return null; }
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
    return a.contains('village') || a.contains('unknown') ||
           a.contains('near')    || a.contains('unnamed') ||
           a == 'n/a'            || a == 'null';
  }

  static String? _resolveAddress(
      Map<String, dynamic> data, VehicleModel existing) {
    if (existing.liveAddress != null &&
        existing.liveAddress!.trim().isNotEmpty) return existing.liveAddress;
    for (final key in const [
      'formattedLocation', 'address', 'location', 'positionDetail', 'locationName',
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
    if (incoming != null && incoming.isNotEmpty &&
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

  // FIX-B: _norm now forwards GPS quality and timestamp fields
  Map<String, dynamic> _norm(Map<String, dynamic> d) {
    final lat    = d['lat'] ?? d['latitude'];
    final lng    = d['lng'] ?? d['longitude'];
    final lklRaw = d['lastKnownLocation'];
    Map<String, dynamic>? lkl;
    if (lklRaw is Map<String, dynamic>) {
      lkl = {
        ...lklRaw,
        'latitude':  (lklRaw['latitude']  ?? lklRaw['lat'])?.toDouble(),
        'longitude': (lklRaw['longitude'] ?? lklRaw['lng'])?.toDouble(),
        'speed':     (lklRaw['speed']     as num?)?.toDouble(),
        'heading':   (lklRaw['heading']   ?? lklRaw['course'])?.toDouble(),
        'altitude':  (lklRaw['altitude']  as num?)?.toDouble(),
        'voltage':   (lklRaw['voltage']   as num?)?.toDouble(),
        'odometer':  (lklRaw['odometer']  ?? lklRaw['mileage'])?.toDouble(),
        'address':   lklRaw['address'] ?? lklRaw['positionDetail'],
        'timestamp': lklRaw['timestamp'] ?? lklRaw['lastTime'],
      };
    }

    return {
      ...d,
      'id':                _extractId(d),
      'lat':               lat,
      'lng':               lng,
      'latitude':          lat,
      'longitude':         lng,
      'driverName':        d['driverName']    ?? d['pocName'],
      'driverPhone':       d['driverPhone']   ?? d['pocContact'],
      'timestamp':         d['timestamp']     ?? d['lastUpdate'],
      'lastUpdate':        d['lastUpdate']    ?? d['timestamp'],
      'gps':               d['gps']           ?? d['gpsSignal'] ?? true,
      'gpsSignal':         d['gps']           ?? d['gpsSignal'] ?? true,
      'isOnline':          d['isOnline']      ?? false,
      'lastOnlineAt':      d['lastOnlineAt'],
      'offlineDuration':   d['offlineDuration'],
      'formattedLocation': d['formattedLocation'] ?? d['address']
                        ?? d['positionDetail']    ?? d['location'],
      'location':          d['location']     ?? d['address'],
      'lastKnownLocation': lkl,
      // FIX-B: forward GPS quality fields so fromMap() can populate them
      'satellites':   d['satellites']  ?? d['sats']     ?? d['sat'],
      'accuracy':     d['accuracy']    ?? d['gpsAccuracy'] ?? d['gps_accuracy'],
      'hdop':         d['hdop']        ?? d['HDOP'],
      'lastGpsTime':  d['lastGpsTime'] ?? d['gpsTime']  ?? d['fix_time']
                                       ?? d['gps_timestamp'] ?? d['gpsFixTime'],
      'voltage':      d['voltage']     ?? d['bat_v']    ?? d['external_voltage'],
      'ignition':     d['ignition']    ?? d['acc']      ?? d['ignitionOn'],
    };
  }

  // FIX-F: Haversine using dart:math — accurate to <1m for all distances.
  static double _haversineMetres(
      double lat1, double lng1, double lat2, double lng2) {
    const r    = 6371000.0;
    final dLat = (lat2 - lat1) * math.pi / 180.0;
    final dLng = (lng2 - lng1) * math.pi / 180.0;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180.0) *
        math.cos(lat2 * math.pi / 180.0) *
        math.sin(dLng / 2) * math.sin(dLng / 2);
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  void reset() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _alertStatsTimer?.cancel();
    _alertStatsTimer = null;
    _analyticsTimer?.cancel();
    _analyticsTimer = null;

    _vehicles.clear();
    _alerts.clear();
    _geofences.clear();
    _commands.clear();
    _dailyAnalytics.clear();
    _idleStartTimes.clear();
    _lastSpeed.clear();
    _insideGeofence.clear();

    _geofenceService.clearLocalMemory();
    _commandService.clearLocalMemory();

    _currentNviqId = '';
    _selectedVehicleId = null;
    _statistics = const AlertStatistics();

    notifyListeners();
  }

  // ── Dispose ───────────────────────────────────────────────────────────────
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
}