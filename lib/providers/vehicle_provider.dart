import 'dart:async';
import 'package:flutter/material.dart';
import '../models/vehicle_model.dart';
import '../models/alert_model.dart';
import '../services/api_service.dart';

/// ==========================================
/// CENTRALIZED FLEET STATE MANAGEMENT
/// ==========================================
class FleetProvider extends ChangeNotifier {
  // ================= VEHICLE STATE =================
  List<VehicleModel> _vehicles = [];
  List<VehicleModel> get vehicles => List.unmodifiable(_vehicles);
  
  String? _selectedVehicleId;
  String? get selectedVehicleId => _selectedVehicleId;
  
  VehicleModel? get selectedVehicle {
    if (_vehicles.isEmpty) return null;
    try {
      return _selectedVehicleId != null
          ? _vehicles.firstWhere((v) => v.id == _selectedVehicleId)
          : _vehicles.first;
    } catch (_) {
      return _vehicles.first;
    }
  }

  // ================= ALERT STATE =================
  List<AlertModel> _alerts = [];
  List<AlertModel> get alerts => List.unmodifiable(_alerts);
  List<AlertModel> get unreadAlerts => _alerts.where((a) => !a.isRead).toList();
  int get alertCount => unreadAlerts.length;
  
  // FIXED: isUrgent was causing errors. Replaced with AlertPriority check.
  int get criticalAlertCount => 
      _alerts.where((a) => !a.isRead && a.priority == AlertPriority.critical).length;

  // ================= ANALYTICS STATE =================
  Map<String, dynamic> _analytics = {};
  Map<String, dynamic> get analytics => Map.unmodifiable(_analytics);
  
  int get totalVehicles => _vehicles.length;
  int get liveVehicles => _vehicles.where((v) => v.isLive).length;
  int get movingVehicles => _vehicles.where((v) => v.status == 'moving').length;
  int get idleVehicles => _vehicles.where((v) => v.status == 'idle').length;
  
  double get avgSpeed {
    final moving = _vehicles.where((v) => v.speed > 0);
    if (moving.isEmpty) return 0.0;
    return moving.map((v) => v.speed).reduce((a, b) => a + b) / moving.length;
  }
  
  double get totalDistance => _analytics['totalDistance'] ?? 0.0;
  int get totalTrips => _analytics['totalTrips'] ?? 0;

  // ================= SETTINGS STATE =================
  bool _notificationsEnabled = true;
  bool _autoRefreshEnabled = true;
  bool _darkModeEnabled = true;
  Duration _refreshInterval = const Duration(seconds: 10);
  
  bool get notificationsEnabled => _notificationsEnabled;
  bool get autoRefreshEnabled => _autoRefreshEnabled;
  bool get darkModeEnabled => _darkModeEnabled;
  Duration get refreshInterval => _refreshInterval;

  // ================= USER STATE =================
  String _userName = "Pranjal Sharma";
  String _userEmail = "admin@nviqlogistics.com";
  String _userLocation = "Agra, UP";
  String _userPlan = "Premium Plan";
  
  String get userName => _userName;
  String get userEmail => _userEmail;
  String get userLocation => _userLocation;
  String get userPlan => _userPlan;

  // ================= INTERNAL STATE =================
  Timer? _refreshTimer;
  Timer? _alertMonitorTimer;
  bool _isLoading = false;
  bool get isLoading => _isLoading;
  
  String? _error;
  String? get error => _error;

  // ================= CONSTRUCTOR =================
  FleetProvider() {
    _initializeProvider();
  }

  Future<void> _initializeProvider() async {
    _isLoading = true;
    notifyListeners();
    
    try {
      await refreshVehicles();
      await refreshAlerts();
      _calculateAnalytics();
      
      if (_autoRefreshEnabled) {
        startAutoRefresh();
      }
      _startAlertMonitor();
      
      _error = null;
    } catch (e) {
      _error = e.toString();
      debugPrint("Provider init error: $e");
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // ================= VEHICLE MANAGEMENT =================

  Future<bool> addVehicle(VehicleModel vehicle) async {
    try {
      _vehicles.add(vehicle);
      notifyListeners();
      
      final success = await ApiService.registerVehicle(vehicle.toMap());
      
      if (success) {
        _generateVehicleRegisteredAlert(vehicle);
      }
      
      _calculateAnalytics();
      return true;
    } catch (e) {
      _vehicles.removeWhere((v) => v.id == vehicle.id);
      notifyListeners();
      return false;
    }
  }

  void updateVehicle(String vehicleId, VehicleModel updatedVehicle) {
    final index = _vehicles.indexWhere((v) => v.id == vehicleId);
    if (index != -1) {
      _vehicles[index] = updatedVehicle;
      notifyListeners();
      _calculateAnalytics();
    }
  }

  void removeVehicle(String vehicleId) {
    _vehicles.removeWhere((v) => v.id == vehicleId);
    if (_selectedVehicleId == vehicleId) {
      _selectedVehicleId = _vehicles.isNotEmpty ? _vehicles.first.id : null;
    }
    notifyListeners();
    _calculateAnalytics();
  }

  void selectVehicle(String vehicleId) {
    _selectedVehicleId = vehicleId;
    notifyListeners();
  }

  Future<void> refreshVehicles() async {
    try {
      // FIXED: Added List<VehicleModel>.from to solve the List<dynamic> build error
      final results = await ApiService.fetchLiveVehicles();
      final List<VehicleModel> fetchedVehicles = List<VehicleModel>.from(results);
      
      if (fetchedVehicles.isNotEmpty) {
        final localOnly = _vehicles.where((v) => 
          !fetchedVehicles.any((lv) => lv.id == v.id)
        ).toList();
        
        _vehicles = [...localOnly, ...fetchedVehicles];
      }
      _error = null;
      notifyListeners();
    } catch (e) {
      debugPrint("Refresh vehicles error: $e");
      _error = "Sync Failed";
    }
  }

  // ================= ALERT MANAGEMENT =================

  void addAlert(AlertModel alert) {
    final exists = _alerts.any((a) => 
      a.vehicleId == alert.vehicleId && 
      a.type == alert.type &&
      DateTime.now().difference(a.timestamp).inMinutes < 5
    );
    
    if (!exists) {
      _alerts.insert(0, alert);
      notifyListeners();
      
      if (_notificationsEnabled) {
        debugPrint("🔔 NEW ALERT: ${alert.title}");
      }
    }
  }

  void acknowledgeAlert(String alertId) {
    final index = _alerts.indexWhere((a) => a.id == alertId);
    if (index != -1) {
      // FIXED: Changed direct property mutation to copyWith for better state management
      _alerts[index] = _alerts[index].copyWith(isAcknowledged: true, isRead: true);
      notifyListeners();
    }
  }

  void markAlertRead(String alertId) {
    final index = _alerts.indexWhere((a) => a.id == alertId);
    if (index != -1) {
      _alerts[index] = _alerts[index].copyWith(isRead: true, isAcknowledged: true);
      notifyListeners();
    }
  }

  void clearAllAlerts() {
    _alerts.clear();
    notifyListeners();
  }

  Future<void> refreshAlerts() async {
    try {
      // FIXED: Added List<AlertModel>.from to solve the List<dynamic> build error
      final results = await ApiService.fetchAlerts();
      _alerts = List<AlertModel>.from(results);
      notifyListeners();
    } catch (e) {
      debugPrint("Refresh alerts error: $e");
    }
  }

  // ================= ANALYTICS =================

  void _calculateAnalytics() {
    if (_vehicles.isEmpty) return;
    
    _analytics = {
      'totalDistance': 125.8 + (_vehicles.length * 15.0),
      'totalTrips': 15 + (_vehicles.length * 2),
      'avgSpeed': avgSpeed,
      'uptime': (liveVehicles / totalVehicles * 100),
    };
  }

  Future<Map<String, dynamic>> getVehicleAnalytics(String vehicleId) async {
    return await ApiService.fetchVehicleAnalytics(vehicleId);
  }

  // ================= SETTINGS & AUTO REFRESH =================

  void setAutoRefreshEnabled(bool enabled) {
    _autoRefreshEnabled = enabled;
    enabled ? startAutoRefresh() : stopAutoRefresh();
    notifyListeners();
  }

  void startAutoRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(_refreshInterval, (timer) => refreshVehicles());
  }

  void stopAutoRefresh() => _refreshTimer?.cancel();

  void _startAlertMonitor() {
    _alertMonitorTimer?.cancel();
    _alertMonitorTimer = Timer.periodic(const Duration(seconds: 15), (timer) {
      _checkAlerts();
    });
  }

  void _checkAlerts() {
    for (var vehicle in _vehicles) {
      _checkOverspeed(vehicle);
      _checkLowFuel(vehicle);
    }
  }

  void _checkOverspeed(VehicleModel vehicle) {
    if (vehicle.speed > 80 && vehicle.isLive) {
      addAlert(AlertModel(
        id: 'os_${DateTime.now().millisecondsSinceEpoch}',
        vehicleId: vehicle.id,
        vehicleName: vehicle.name,
        vehicleReg: vehicle.vehicleReg ?? '',
        title: '🚨 Overspeed Alert',
        message: '${vehicle.name} is at ${vehicle.speed.toStringAsFixed(0)} km/h',
        type: AlertType.overspeed,
        priority: AlertPriority.critical,
        timestamp: DateTime.now(),
        latitude: vehicle.lat,
        longitude: vehicle.lng,
      ));
    }
  }

  void _checkLowFuel(VehicleModel vehicle) {
    if (vehicle.fuel < 15) {
      addAlert(AlertModel(
        id: 'fuel_${DateTime.now().millisecondsSinceEpoch}',
        vehicleId: vehicle.id,
        vehicleName: vehicle.name,
        vehicleReg: vehicle.vehicleReg ?? '',
        title: '⛽ Low Fuel Warning',
        message: 'Fuel is at ${vehicle.fuel.toStringAsFixed(0)}%',
        type: AlertType.lowFuel,
        priority: AlertPriority.medium,
        timestamp: DateTime.now(),
        latitude: vehicle.lat,
        longitude: vehicle.lng,
      ));
    }
  }

  void _generateVehicleRegisteredAlert(VehicleModel vehicle) {
    addAlert(AlertModel(
      id: 'reg_${DateTime.now().millisecondsSinceEpoch}',
      vehicleId: vehicle.id,
      vehicleName: vehicle.name,
      vehicleReg: vehicle.vehicleReg ?? '',
      title: '✅ Vehicle Registered',
      message: '${vehicle.name} added to your fleet',
      type: AlertType.ignitionOn,
      priority: AlertPriority.low,
      timestamp: DateTime.now(),
      latitude: vehicle.lat,
      longitude: vehicle.lng,
    ));
  }

  @override
  void dispose() {
    stopAutoRefresh();
    _alertMonitorTimer?.cancel();
    super.dispose();
  }
}