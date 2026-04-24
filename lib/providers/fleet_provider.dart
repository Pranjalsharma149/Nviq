// lib/providers/fleet_provider.dart

import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/vehicle_model.dart';
import '../models/alert_model.dart';
import '../services/api_service.dart';
import '../services/socket_service.dart';
import '../services/alert_engine_service.dart'; // ✅ NEW

class FleetProvider extends ChangeNotifier {
  final Map<String, VehicleModel> _vehicles = {};
  final Map<String, AlertModel>   _alerts   = {};

  bool    _loading         = false;
  bool    _alertsLoading   = false;
  String? _error;
  String? _alertError;
  bool    _socketConnected = false;
  Timer?  _refreshTimer;
  String? _selectedVehicleId;
  void Function(Map<String, dynamic>)? _liveTrackingHandler;

  // ✅ NEW — real-time alert detection engine
  final AlertService _alertEngine = AlertService();

  // ── Vehicle getters ────────────────────────────────────────────────────────
  List<VehicleModel> get vehicles      => _vehicles.values.toList();
  int                get totalVehicles => _vehicles.length;

  int get onlineVehicles  => _vehicles.values.where((v) => v.isOnline).length;
  int get offlineVehicles => _vehicles.values.where((v) => !v.isOnline).length;
  int get liveVehicles    => _vehicles.values.where((v) => v.isLive).length;
  int get movingVehicles  => _vehicles.values.where((v) => v.status == VehicleStatus.moving).length;
  int get idleVehicles    => _vehicles.values.where((v) => v.status == VehicleStatus.idle).length;

  List<VehicleModel> get longOfflineVehicles => _vehicles.values
      .where((v) => !v.isOnline && v.lastOnlineAt != null &&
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

  // ── Alert getters ──────────────────────────────────────────────────────────
  bool    get alertsLoading       => _alertsLoading;
  String? get alertError          => _alertError;
  int     get totalAlertCount     => _alerts.length;
  int     get alertCount          => totalAlertCount;
  int     get unreadAlertCount    => _alerts.values.where((a) => !a.isRead).length;
  int     get criticalAlertCount  =>
      _alerts.values.where((a) => a.priority == AlertPriority.critical && !a.isRead).length;
  int     get criticalUnreadCount => criticalAlertCount;
  bool    get isSocketConnected   => _socketConnected;
  bool    get isLoading           => _loading;
  String? get error               => _error;

  List<AlertModel> get alerts =>
      _alerts.values.toList()..sort((a, b) => b.timestamp.compareTo(a.timestamp));

  List<AlertModel> alertsByPriority(AlertPriority? priority) {
    final list = priority == null
        ? _alerts.values.toList()
        : _alerts.values.where((a) => a.priority == priority).toList();
    return list..sort((a, b) => b.timestamp.compareTo(a.timestamp));
  }

  Map<AlertPriority, int> get alertCountsByPriority => {
    for (final p in AlertPriority.values)
      p: _alerts.values.where((a) => a.priority == p).length,
  };

  // ── Init ───────────────────────────────────────────────────────────────────
  FleetProvider() { _init(); }

  Future<void> _init() async {
    _loading = true;
    notifyListeners();
    try {
      await fetchInitialData();

      // ✅ NEW — init alert engine BEFORE socket so it catches every event
      _alertEngine.init((AlertModel alert) {
        addAlert(alert);
      });

      _setupSocket();
      _startAutoRefresh();
    } catch (e) {
      _error = 'Init failed: $e';
    }
    _loading = false;
    notifyListeners();
  }

  // ── Data ───────────────────────────────────────────────────────────────────
  Future<void> fetchInitialData() async {
    try {
      final vehicles = await ApiService().fetchLiveVehicles();
      final alerts   = await ApiService().fetchAlerts();
      _vehicles.clear();
      for (final v in vehicles) _vehicles[v.id] = v;
      _alerts.clear();
      for (final a in alerts)   _alerts[a.id]   = a;
      notifyListeners();
    } catch (e) {
      _error = 'Failed to load: $e';
      notifyListeners();
    }
  }

  Future<void> refreshVehicles({required bool force}) async {
    try {
      final vehicles = await ApiService().fetchLiveVehicles();
      for (final v in vehicles) {
        final existing = _vehicles[v.id];
        _vehicles[v.id] = (existing != null && v.lastKnownLocation == null)
            ? v.copyWith(lastKnownLocation: existing.lastKnownLocation)
            : v;
      }
      notifyListeners();
    } catch (e) {
      debugPrint('refreshVehicles: $e');
    }
  }

  Future<List<AlertModel>> refreshAlerts() async {
    _alertsLoading = true; _alertError = null; notifyListeners();
    try {
      final alerts = await ApiService().fetchAlerts();
      for (final a in alerts) _alerts[a.id] = a;
      _alertsLoading = false; notifyListeners();
      return alerts;
    } catch (e) {
      _alertsLoading = false;
      _alertError    = 'Failed to load alerts';
      notifyListeners();
      return [];
    }
  }

  // ── Socket ─────────────────────────────────────────────────────────────────
  void _setupSocket() {
    final socket = SocketService();

    socket.onConnectionChange = (connected, _) {
      _socketConnected = connected;
      notifyListeners();
    };

    socket.onInitialData = (vehicles) {
      for (final v in vehicles) _vehicles[v.id] = v;
      notifyListeners();
    };

    socket.onVehicleMovement = (data) {
      // Forward to live tracking screen (map updates)
      _liveTrackingHandler?.call(data);

      final event = data['_socketEvent']?.toString();
      final id    = data['id']?.toString() ?? data['vehicleId']?.toString() ?? '';
      if (id.isEmpty) return;

      // ── Handle CRUD socket events ────────────────────────────────────────
      if (event == 'removed') {
        _alertEngine.clearVehicle(id); // ✅ NEW — clean up alert state
        _vehicles.remove(id);
        notifyListeners();
        return;
      }

      if (event == 'added' || (!_vehicles.containsKey(id) && data['name'] != null)) {
        try {
          final v = VehicleModel.fromMap(_norm(data));
          if (v.id.isNotEmpty) { _vehicles[v.id] = v; notifyListeners(); }
        } catch (_) {}
        return;
      }

      final existing = _vehicles[id];
      if (existing == null) return;

      final newIsOnline = data['isOnline'] is bool
          ? data['isOnline'] as bool
          : existing.isOnline;

      final updated = existing.copyWith(
        lat:        _d(data['lat'],     existing.lat),
        lng:        _d(data['lng'],     existing.lng),
        speed:      _d(data['speed'],   existing.speed),
        heading:    _d(data['heading'], existing.heading),
        gpsSignal:  data['gpsSignal'] is bool
            ? data['gpsSignal'] as bool
            : existing.gpsSignal,
        isLive:     data['isLive'] is bool
            ? data['isLive'] as bool
            : true,
        isOnline:   newIsOnline,
        lastUpdate: DateTime.now(),
        status:     _parseStatus(data['status']) ?? existing.status,
      );

      _vehicles[id] = updated;

      // ✅ NEW — run real-time alert detection on every GPS tick
      _alertEngine.processMovement(data, updated);

      notifyListeners();
    };

    // ✅ Backend-generated alerts (geofenceExit, powerCut, lowBattery, etc.)
    // come through socket.onNewAlert — wire them through alert engine
    // so they get the same cooldown protection before reaching the UI.
    socket.onNewAlert = (alert) {
      _alertEngine.processBackendAlert(alert); // ✅ NEW — cooldown protected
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
        notifyListeners();
        break;
      }
    }
  }

  void setVehicleMovementHandler(void Function(Map<String, dynamic>)? h) {
    _liveTrackingHandler = h;
  }

  void updateVehiclePositionFromSocket(String id, Map<String, dynamic> data) {
    final existing = _vehicles[id];
    if (existing == null) return;
    _vehicles[id] = existing.copyWith(
      lat:        _d(data['lat'],     existing.lat),
      lng:        _d(data['lng'],     existing.lng),
      speed:      _d(data['speed'],   existing.speed),
      heading:    _d(data['heading'], existing.heading),
      gpsSignal:  data['gpsSignal'] is bool
          ? data['gpsSignal'] as bool
          : existing.gpsSignal,
      lastUpdate: DateTime.now(),
    );
    notifyListeners();
  }

  // ── Vehicle CRUD ───────────────────────────────────────────────────────────
  void selectVehicle(String id) { _selectedVehicleId = id; notifyListeners(); }

  Future<bool> addVehicle(VehicleModel vehicle) async {
    _vehicles[vehicle.id] = vehicle;
    notifyListeners();
    try {
      await ApiService().registerVehicle(vehicle.toMap());
      await refreshVehicles(force: true);
      return true;
    } catch (e) {
      debugPrint('addVehicle: $e');
      return false;
    }
  }

  Future<bool> registerVehicleWithImei({
    required VehicleModel vehicle,
    required String imei,
  }) async {
    _vehicles[vehicle.id] = vehicle;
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
      };
      final ok = await ApiService().registerVehicle(payload);
      if (ok) await refreshVehicles(force: true);
      return ok;
    } catch (e) {
      debugPrint('registerVehicleWithImei: $e');
      return false;
    }
  }

  bool updateVehicle(String id, VehicleModel updated) {
    if (!_vehicles.containsKey(id)) return false;
    _vehicles[id] = updated;
    notifyListeners();
    ApiService().updateVehicle(id, updated.toMap()).catchError((_) {});
    return true;
  }

  bool removeVehicle(String id) {
    _alertEngine.clearVehicle(id); // ✅ NEW — clean up alert state
    _vehicles.remove(id);
    notifyListeners();
    ApiService().deleteVehicle(id).catchError((_) {});
    return true;
  }

  // ── Alerts ─────────────────────────────────────────────────────────────────
  void addAlert(AlertModel alert) {
    // Skip if duplicate ID already exists and is not newer
    final existing = _alerts[alert.id];
    if (existing != null &&
        !alert.timestamp.isAfter(existing.timestamp)) return;
    _alerts[alert.id] = alert;
    notifyListeners();
  }

  void removeAlert(String id)  { _alerts.remove(id);  notifyListeners(); }
  void clearAllAlerts()        { _alerts.clear();      notifyListeners(); }

  void markAlertRead(String id) {
    final a = _alerts[id]; if (a == null) return;
    _alerts[id] = a.copyWith(isRead: true); notifyListeners();
  }

  void markAllAlertsRead() {
    for (final k in _alerts.keys.toList()) {
      final a = _alerts[k]!;
      if (!a.isRead) _alerts[k] = a.copyWith(isRead: true);
    }
    notifyListeners();
  }

  Future<void> acknowledgeAlert(String id) async {
    final a = _alerts[id]; if (a == null) return;
    _alerts[id] = a.copyWith(isRead: true, isAcknowledged: true);
    notifyListeners();
    ApiService().acknowledgeAlert(id).catchError((_) {});
  }

  Future<void> acknowledgeAllAlerts() async {
    markAllAlertsRead();
    ApiService().acknowledgeAllAlerts().catchError((_) {});
  }

  // ── Profile ────────────────────────────────────────────────────────────────
  void updateUserProfile({
    required String name,
    required String email,
    required String location,
    required String plan,
  }) => notifyListeners();

  // ── Auto refresh ───────────────────────────────────────────────────────────
  void _startAutoRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      refreshVehicles(force: false);
    });
  }

  // ── Helpers ────────────────────────────────────────────────────────────────
  static double? _d(dynamic v, double? fb) {
    if (v == null) return fb;
    if (v is num)  return v.toDouble();
    return double.tryParse(v.toString()) ?? fb;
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

  Map<String, dynamic> _norm(Map<String, dynamic> d) {
    final lat = (d['lat'] ?? d['latitude']);
    final lng = (d['lng'] ?? d['longitude']);

    final lklRaw = d['lastKnownLocation'];
    Map<String, dynamic>? lkl;
    if (lklRaw is Map<String, dynamic>) {
      lkl = {
        ...lklRaw,
        'latitude':  (lklRaw['latitude']  ?? lklRaw['lat']  as num?)?.toDouble(),
        'longitude': (lklRaw['longitude'] ?? lklRaw['lng']  as num?)?.toDouble(),
        'speed':     (lklRaw['speed']    as num?)?.toDouble(),
        'heading':   (lklRaw['heading']  as num?)?.toDouble(),
        'altitude':  (lklRaw['altitude'] as num?)?.toDouble(),
        'voltage':   (lklRaw['voltage']  as num?)?.toDouble(),
        'odometer':  (lklRaw['odometer'] as num?)?.toDouble(),
        'address':    lklRaw['address']   as String?,
        'timestamp':  lklRaw['timestamp'] as String?,
      };
    }

    return {
      ...d,
      'id':          (d['id'] ?? d['vehicleId'] ?? d['_id'] ?? '').toString(),
      'lat':          lat,
      'lng':          lng,
      'latitude':     lat,
      'longitude':    lng,
      'driverName':   d['driverName']  ?? d['pocName'],
      'driverPhone':  d['driverPhone'] ?? d['pocContact'],
      'timestamp':    d['timestamp']   ?? d['lastUpdate'],
      'gps':          d['gps']         ?? d['gpsSignal'] ?? true,
      'gpsSignal':    d['gps']         ?? d['gpsSignal'] ?? true,
      'isOnline':          d['isOnline']       ?? false,
      'lastOnlineAt':      d['lastOnlineAt'],
      'offlineDuration':   d['offlineDuration'],
      'lastKnownLocation': lkl,
    };
  }

  // ── Dispose ────────────────────────────────────────────────────────────────
  @override
  void dispose() {
    _alertEngine.dispose(); // ✅ NEW
    _refreshTimer?.cancel();
    SocketService().disconnect();
    super.dispose();
  }
}