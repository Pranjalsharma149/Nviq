import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import '../models/geofence_model.dart';

class GeofenceService {
  static const String _geofenceKey = 'geofences_v1';
  
  final Map<String, GeofenceModel> _geofences = {};
  final StreamController<GeofenceModel> _geofenceTriggered = 
      StreamController<GeofenceModel>.broadcast();

  Stream<GeofenceModel> get onGeofenceTriggered => _geofenceTriggered.stream;

  Future<void> saveGeofence(GeofenceModel geofence) async {
    _geofences[geofence.id] = geofence;
    await _persistGeofences();
  }

  Future<void> deleteGeofence(String id) async {
    _geofences.remove(id);
    await _persistGeofences();
  }

  List<GeofenceModel> getGeofencesForVehicle(String vehicleId) {
    return _geofences.values
        .where((g) => g.vehicleId == vehicleId)
        .toList();
  }

  Future<void> checkGeofences(String vehicleId, double lat, double lng) async {
    final geofences = getGeofencesForVehicle(vehicleId);
    
    for (final geofence in geofences) {
      final isInside = geofence.isVehicleInside(lat, lng);
      
      if (isInside && geofence.status != GeofenceStatus.triggered) {
        // Vehicle entered geofence
        if (geofence.alertType == GeofenceAlertType.entry ||
            geofence.alertType == GeofenceAlertType.both) {
          _triggerGeofence(geofence, 'Entry');
        }
      } else if (!isInside && geofence.status == GeofenceStatus.triggered) {
        // Vehicle exited geofence
        if (geofence.alertType == GeofenceAlertType.exit ||
            geofence.alertType == GeofenceAlertType.both) {
          _triggerGeofence(geofence, 'Exit');
        }
      }
    }
  }

  void _triggerGeofence(GeofenceModel geofence, String type) {
    final triggered = geofence.copyWith(
      status: GeofenceStatus.triggered,
      triggeredAt: DateTime.now(),
    );
    _geofences[geofence.id] = triggered;
    _geofenceTriggered.add(triggered);
  }

  Future<void> _persistGeofences() async {
    final prefs = await SharedPreferences.getInstance();
    final json = jsonEncode(
      _geofences.values.map((g) => g.toJson()).toList(),
    );
    await prefs.setString(_geofenceKey, json);
  }

  Future<void> loadGeofences() async {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString(_geofenceKey);
    if (json != null) {
      final list = jsonDecode(json) as List<dynamic>;
      for (final item in list) {
        final geofence = GeofenceModel.fromJson(item as Map<String, dynamic>);
        _geofences[geofence.id] = geofence;
      }
    }
  }

  void clearLocalMemory() {
    _geofences.clear();
  }

  void dispose() {
    _geofenceTriggered.close();
  }
}