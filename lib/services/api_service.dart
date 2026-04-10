// lib/services/api_service.dart
//
// This file is the SINGLE source of truth for all HTTP communication
// between the Flutter app and the NVIQ Node.js backend (port 5000).
//
// ✅ Matches Vehicle model fields: lat/lng, vehicleReg, pocName, pocContact, type, etc.
// ✅ Matches Alert model fields:   vehicleId, vehicleReg, type, priority, etc.
// ✅ Auth: JWT stored in SharedPreferences, sent as Bearer token.
// ✅ SKIP_AUTH=true in .env means backend accepts requests without token in dev.

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/vehicle_model.dart';
import '../models/alert_model.dart';

class ApiService {
  // ── Base URL — change to your server IP when testing on a real device ──────
  // Emulator:     http://10.0.2.2:5000
  // Real device:  http://192.168.x.x:5000   (your PC's local IP)
  // Production:   https://api.yourdomain.com
  static const String baseUrl = 'http://10.0.2.2:5000';

  // ── Shared http client for connection reuse ────────────────────────────────
  static final http.Client _client = http.Client();

  // ── Request timeout ────────────────────────────────────────────────────────
  static const Duration _timeout = Duration(seconds: 10);

  // ─────────────────────────────────────────────────────────────────────────
  // AUTH HELPERS
  // ─────────────────────────────────────────────────────────────────────────

  /// Returns headers with JWT if stored, otherwise plain JSON headers.
  /// In dev with SKIP_AUTH=true the backend ignores the token anyway.
  static Future<Map<String, String>> _headers() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('nviq_token') ?? '';
      return {
        'Content-Type': 'application/json',
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      };
    } catch (_) {
      return {'Content-Type': 'application/json'};
    }
  }

  /// Save JWT after login / register.
  static Future<void> saveToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('nviq_token', token);
  }

  /// Clear JWT on logout.
  static Future<void> clearToken() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('nviq_token');
  }

  // ─────────────────────────────────────────────────────────────────────────
  // AUTH
  // ─────────────────────────────────────────────────────────────────────────

  /// POST /api/auth/login
  /// Returns { success, token, data: { id, name, email, role } }
  static Future<Map<String, dynamic>> login(
      String email, String password) async {
    try {
      final res = await _client
          .post(
            Uri.parse('$baseUrl/api/auth/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'email': email, 'password': password}),
          )
          .timeout(_timeout);

      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 200 && json['token'] != null) {
        await saveToken(json['token'] as String);
      }
      return json;
    } catch (e) {
      debugPrint('ApiService.login error: $e');
      return {'success': false, 'message': e.toString()};
    }
  }

  /// POST /api/auth/register
  static Future<Map<String, dynamic>> register(
      String name, String email, String password) async {
    try {
      final res = await _client
          .post(
            Uri.parse('$baseUrl/api/auth/register'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(
                {'name': name, 'email': email, 'password': password}),
          )
          .timeout(_timeout);

      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 201 && json['token'] != null) {
        await saveToken(json['token'] as String);
      }
      return json;
    } catch (e) {
      debugPrint('ApiService.register error: $e');
      return {'success': false, 'message': e.toString()};
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // VEHICLES
  // ─────────────────────────────────────────────────────────────────────────

  /// GET /api/tracking  → list of VehicleModel
  ///
  /// Backend returns:
  ///   { success: true, count: N, data: [ vehicleDoc, ... ] }
  ///
  /// Each vehicleDoc has: _id, name, vehicleReg, type, status, speed,
  ///   fuel, batteryLevel, heading, latitude, longitude, gpsSignal, isLive,
  ///   lastUpdate, history { TODAY, WEEK, MONTH }
  ///
  /// VehicleModel.fromMap() handles all field aliases (lat/latitude, etc.)
  static Future<List<VehicleModel>> fetchLiveVehicles() async {
    try {
      final res = await _client
          .get(Uri.parse('$baseUrl/api/tracking'),
              headers: await _headers())
          .timeout(_timeout);

      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        // Backend wraps in { data: [...] } or returns array directly
        final rawList = body['data'] ?? body;
        if (rawList is List) {
          return rawList.map((e) {
            final map = Map<String, dynamic>.from(e as Map);
            // Alias: backend uses 'latitude'/'longitude', model accepts both
            if (!map.containsKey('lat') && map.containsKey('latitude')) {
              map['lat'] = map['latitude'];
            }
            if (!map.containsKey('lng') && map.containsKey('longitude')) {
              map['lng'] = map['longitude'];
            }
            // Alias: backend uses '_id', model uses 'id'
            if (!map.containsKey('id') && map.containsKey('_id')) {
              map['id'] = map['_id'];
            }
            return VehicleModel.fromMap(map);
          }).toList();
        }
      }
      debugPrint('fetchLiveVehicles: ${res.statusCode} ${res.body}');
      return [];
    } catch (e) {
      debugPrint('ApiService.fetchLiveVehicles error: $e');
      return [];
    }
  }

  /// GET /api/vehicles/:id
  static Future<VehicleModel?> fetchVehicleById(String vehicleId) async {
    try {
      final res = await _client
          .get(Uri.parse('$baseUrl/api/vehicles/$vehicleId'),
              headers: await _headers())
          .timeout(_timeout);

      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final map  = Map<String, dynamic>.from(body['data'] ?? body);
        if (!map.containsKey('lat') && map.containsKey('latitude'))  map['lat'] = map['latitude'];
        if (!map.containsKey('lng') && map.containsKey('longitude')) map['lng'] = map['longitude'];
        if (!map.containsKey('id')  && map.containsKey('_id'))       map['id']  = map['_id'];
        return VehicleModel.fromMap(map);
      }
      return null;
    } catch (e) {
      debugPrint('ApiService.fetchVehicleById error: $e');
      return null;
    }
  }

  /// POST /api/vehicles — register a new vehicle
  ///
  /// Flutter sends: { name, vehicleReg, type, pocName, pocContact,
  ///                   latitude, longitude, status, fuel, batteryLevel,
  ///                   heading, isLive, gpsSignal }
  static Future<bool> registerVehicle(Map<String, dynamic> vehicleData) async {
    try {
      // Normalize field names before sending to backend
      final payload = <String, dynamic>{
        'name':         vehicleData['vehicleReg'] ?? vehicleData['name'] ?? 'Unknown',
        'vehicleReg':   vehicleData['vehicleReg'] ?? vehicleData['name'],
        'type':         vehicleData['type'] ?? 'car',
        'latitude':     vehicleData['lat']  ?? vehicleData['latitude']  ?? 27.1767,
        'longitude':    vehicleData['lng']  ?? vehicleData['longitude'] ?? 78.0081,
        'speed':        vehicleData['speed']        ?? 0,
        'fuel':         vehicleData['fuel']         ?? 100,
        'batteryLevel': vehicleData['batteryLevel'] ?? 100,
        'heading':      vehicleData['heading']      ?? 0,
        'status':       vehicleData['status']       ?? 'idle',
        'gpsSignal':    vehicleData['gpsSignal']    ?? false,
        'isLive':       vehicleData['isLive']       ?? false,
        // Extra Flutter fields stored as meta (backend ignores unknown fields)
        'pocName':      vehicleData['pocName'],
        'pocContact':   vehicleData['pocContact'],
      };

      final res = await _client
          .post(
            Uri.parse('$baseUrl/api/vehicles'),
            headers: await _headers(),
            body: jsonEncode(payload),
          )
          .timeout(_timeout);

      return res.statusCode == 201 || res.statusCode == 200;
    } catch (e) {
      debugPrint('ApiService.registerVehicle error: $e');
      return false;
    }
  }

  /// PUT /api/vehicles/:id — update vehicle details
  static Future<bool> updateVehicle(
      String vehicleId, Map<String, dynamic> data) async {
    try {
      final res = await _client
          .put(
            Uri.parse('$baseUrl/api/vehicles/$vehicleId'),
            headers: await _headers(),
            body: jsonEncode(data),
          )
          .timeout(_timeout);
      return res.statusCode == 200;
    } catch (e) {
      debugPrint('ApiService.updateVehicle error: $e');
      return false;
    }
  }

  /// DELETE /api/vehicles/:id
  static Future<bool> deleteVehicle(String vehicleId) async {
    try {
      final res = await _client
          .delete(Uri.parse('$baseUrl/api/vehicles/$vehicleId'),
              headers: await _headers())
          .timeout(_timeout);
      return res.statusCode == 200;
    } catch (e) {
      debugPrint('ApiService.deleteVehicle error: $e');
      return false;
    }
  }

  /// GET /api/vehicles/stats/summary
  static Future<Map<String, dynamic>> fetchVehicleStats() async {
    try {
      final res = await _client
          .get(Uri.parse('$baseUrl/api/vehicles/stats/summary'),
              headers: await _headers())
          .timeout(_timeout);
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        return body['data'] ?? body;
      }
      return {};
    } catch (e) {
      debugPrint('ApiService.fetchVehicleStats error: $e');
      return {};
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // ALERTS
  // ─────────────────────────────────────────────────────────────────────────

  /// GET /api/alerts?limit=50
  ///
  /// Backend returns:
  ///   { success: true, count: N, data: [ alertDoc, ... ] }
  ///
  /// Each alertDoc has: _id, vehicleId, vehicleName, vehicleReg,
  ///   title, message, type, priority, timestamp, isAcknowledged,
  ///   latitude, longitude, speed
  static Future<List<AlertModel>> fetchAlerts(
      {int limit = 50, bool? acknowledged}) async {
    try {
      String url = '$baseUrl/api/alerts?limit=$limit';
      if (acknowledged != null) url += '&acknowledged=$acknowledged';

      final res = await _client
          .get(Uri.parse(url), headers: await _headers())
          .timeout(_timeout);

      if (res.statusCode == 200) {
        final body    = jsonDecode(res.body) as Map<String, dynamic>;
        final rawList = body['data'] ?? body;
        if (rawList is List) {
          return rawList.map((e) {
            final map = Map<String, dynamic>.from(e as Map);
            // Alias: backend uses '_id'
            if (!map.containsKey('id') && map.containsKey('_id')) {
              map['id'] = map['_id'];
            }
            return AlertModel.fromJson(map);
          }).toList();
        }
      }
      return [];
    } catch (e) {
      debugPrint('ApiService.fetchAlerts error: $e');
      return [];
    }
  }

  /// PUT /api/alerts/:id/acknowledge
  static Future<bool> acknowledgeAlert(String alertId) async {
    try {
      final res = await _client
          .put(
            Uri.parse('$baseUrl/api/alerts/$alertId/acknowledge'),
            headers: await _headers(),
          )
          .timeout(_timeout);
      return res.statusCode == 200;
    } catch (e) {
      debugPrint('ApiService.acknowledgeAlert error: $e');
      return false;
    }
  }

  /// PUT /api/alerts/acknowledge-all
  static Future<bool> acknowledgeAllAlerts() async {
    try {
      final res = await _client
          .put(
            Uri.parse('$baseUrl/api/alerts/acknowledge-all'),
            headers: await _headers(),
          )
          .timeout(_timeout);
      return res.statusCode == 200;
    } catch (e) {
      debugPrint('ApiService.acknowledgeAllAlerts error: $e');
      return false;
    }
  }

  /// GET /api/alerts/unread-count
  static Future<int> fetchUnreadAlertCount() async {
    try {
      final res = await _client
          .get(Uri.parse('$baseUrl/api/alerts/unread-count'),
              headers: await _headers())
          .timeout(_timeout);
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        return (body['count'] as num?)?.toInt() ?? 0;
      }
      return 0;
    } catch (e) {
      return 0;
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // ANALYTICS
  // ─────────────────────────────────────────────────────────────────────────

  /// GET /api/tracking/:id/history  → { TODAY, WEEK, MONTH }
  static Future<Map<String, dynamic>> fetchVehicleAnalytics(
      String vehicleId) async {
    try {
      final res = await _client
          .get(Uri.parse('$baseUrl/api/tracking/$vehicleId/history'),
              headers: await _headers())
          .timeout(_timeout);
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        return body['data'] ?? {};
      }
      return {};
    } catch (e) {
      debugPrint('ApiService.fetchVehicleAnalytics error: $e');
      return {};
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // USER PROFILE
  // ─────────────────────────────────────────────────────────────────────────

  /// GET /api/users/me
  static Future<Map<String, dynamic>> fetchUserProfile() async {
    try {
      final res = await _client
          .get(Uri.parse('$baseUrl/api/users/me'), headers: await _headers())
          .timeout(_timeout);
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        return body['data'] ?? body;
      }
      return {};
    } catch (e) {
      return {};
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // HEALTH CHECK
  // ─────────────────────────────────────────────────────────────────────────

  /// GET /api/health — quick check if server is reachable
  static Future<bool> checkHealth() async {
    try {
      final res = await _client
          .get(Uri.parse('$baseUrl/api/health'))
          .timeout(const Duration(seconds: 5));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }
}