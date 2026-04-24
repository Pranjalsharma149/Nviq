// lib/services/api_service.dart

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show min;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/vehicle_model.dart';
import '../models/alert_model.dart';
import '../config/server_config.dart';

class ApiService {
  static final ApiService _i = ApiService._();
  factory ApiService() => _i;
  ApiService._();

  static String get baseUrl => ServerConfig.serverUrl;
  static String get _base   => baseUrl;

  static final _timeout = Duration(seconds: ServerConfig.timeoutSeconds);
  final http.Client _client = http.Client();

  // ── Token & Headers ────────────────────────────────────────────────────────
  Future<Map<String, String>> _headers() async {
    final p     = await SharedPreferences.getInstance();
    final token = p.getString('nviq_token') ?? '';
    return {
      'Content-Type':                'application/json',
      'Accept':                      'application/json',
      'Authorization':               'Bearer $token',
      'ngrok-skip-browser-warning':  'true',
    };
  }

  static Future<void> saveToken(String token) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('nviq_token', token);
  }

  static Future<void> clearToken() async {
    final p = await SharedPreferences.getInstance();
    await p.remove('nviq_token');
  }

  // ── Core request with retry ────────────────────────────────────────────────
  Future<http.Response> _req(Future<http.Response> Function() fn) async {
    for (int i = 0; i <= 2; i++) {
      try {
        final res = await fn().timeout(_timeout);
        if (res.statusCode >= 500 && i < 2) {
          await Future.delayed(Duration(milliseconds: 800 * (i + 1)));
          continue;
        }
        return res;
      } on TimeoutException {
        if (i == 2) throw const ApiException('Request timed out — check server');
      } on SocketException {
        if (i == 2) throw const ApiException('Cannot connect to server');
      }
    }
    throw const ApiException('Request failed');
  }

  Map<String, dynamic> _json(http.Response res) {
    try {
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      throw ApiException(
        'Invalid server response',
        statusCode: res.statusCode,
      );
    }
  }

  // ── Vehicles ───────────────────────────────────────────────────────────────
  Future<List<VehicleModel>> fetchLiveVehicles() async {
    try {
      final h   = await _headers();
      final res = await _req(() => _client.get(
          Uri.parse('$_base/api/tracking/live'), headers: h));

      // ✅ Debug log — remove after confirming it works
      debugPrint('fetchLiveVehicles: status=${res.statusCode} '
          'body=${res.body.substring(0, min(300, res.body.length))}');

      if (res.statusCode == 401) {
        debugPrint('fetchLiveVehicles: ❌ 401 Not authorized — token missing or expired');
        return [];
      }

      final body = _json(res);

      if (body['success'] != true) {
        debugPrint('fetchLiveVehicles: ❌ success=false message=${body['message']}');
        return [];
      }

      final list = body['data'] as List? ?? [];
      debugPrint('fetchLiveVehicles: ✅ got ${list.length} vehicles');

      return list
          .whereType<Map<String, dynamic>>()
          .map((m) {
            try {
              return VehicleModel.fromMap(_norm(m));
            } catch (e) {
              debugPrint('fetchLiveVehicles: parse error for ${m['id']}: $e');
              return null;
            }
          })
          .whereType<VehicleModel>()
          .toList();
    } catch (e, stack) {
      debugPrint('fetchLiveVehicles: ❌ $e');
      debugPrint('fetchLiveVehicles stack: $stack');
      return [];
    }
  }

  Future<bool> registerVehicle(Map<String, dynamic> data) async {
    try {
      final h = await _headers();

      final double? lat = (data['lat'] as num?)?.toDouble();
      final double? lng = (data['lng'] as num?)?.toDouble();
      final bool hasRealCoords =
          lat != null && lng != null && !(lat == 0.0 && lng == 0.0);

      final payload = <String, dynamic>{
        'name':       data['name']       ?? data['vehicleReg'] ?? 'Vehicle',
        'vehicleReg': data['vehicleReg'] ?? data['name'],
        'type':       data['type']       ?? 'car',
        'pocName':    data['pocName'],
        'pocContact': data['pocContact'],
        'fuel':       data['fuel']       ?? 100,
        'imei':       data['imei'],
      };

      if (hasRealCoords) {
        payload['latitude']  = lat;
        payload['longitude'] = lng;
      }

      final res = await _req(() => _client.post(
        Uri.parse('$_base/api/vehicles'),
        headers: h,
        body:    jsonEncode(payload),
      ));
      return _json(res)['success'] == true;
    } catch (e) {
      debugPrint('registerVehicle: $e');
      return false;
    }
  }

  Future<bool> updateVehicle(String id, Map<String, dynamic> data) async {
    try {
      final h   = await _headers();
      final res = await _req(() => _client.put(
          Uri.parse('$_base/api/vehicles/$id'),
          headers: h,
          body:    jsonEncode(data)));
      return _json(res)['success'] == true;
    } catch (_) { return false; }
  }

  Future<bool> deleteVehicle(String id) async {
    try {
      final h   = await _headers();
      final res = await _req(() => _client.delete(
          Uri.parse('$_base/api/vehicles/$id'), headers: h));
      return _json(res)['success'] == true;
    } catch (_) { return false; }
  }

  // ── Alerts ─────────────────────────────────────────────────────────────────
  Future<List<AlertModel>> fetchAlerts({int limit = 50}) async {
    try {
      final h   = await _headers();
      final res = await _req(() => _client.get(
          Uri.parse('$_base/api/alerts?limit=$limit'), headers: h));
      final body = _json(res);
      if (body['success'] != true) return [];
      return (body['data'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(AlertModel.fromJson)
          .toList();
    } catch (_) { return []; }
  }

  Future<bool> acknowledgeAlert(String id) async {
    try {
      final h   = await _headers();
      final res = await _req(() => _client.put(
          Uri.parse('$_base/api/alerts/$id/acknowledge'), headers: h));
      return _json(res)['success'] == true;
    } catch (_) { return false; }
  }

  Future<bool> acknowledgeAllAlerts() async {
    try {
      final h   = await _headers();
      final res = await _req(() => _client.put(
          Uri.parse('$_base/api/alerts/acknowledge-all'), headers: h));
      return _json(res)['success'] == true;
    } catch (_) { return false; }
  }

  Future<int> fetchUnreadAlertCount() async {
    try {
      final h   = await _headers();
      final res = await _req(() => _client.get(
          Uri.parse('$_base/api/alerts/unread-count'), headers: h));
      return (_json(res)['count'] as num?)?.toInt() ?? 0;
    } catch (_) { return 0; }
  }

  // ── Profile ────────────────────────────────────────────────────────────────
  Future<Map<String, dynamic>> fetchUserProfile({
    String name = '', String email = '',
    String phone = '', String location = '',
  }) async {
    try {
      final h   = await _headers();
      final res = await _req(() => _client.get(
          Uri.parse('$_base/api/auth/me'), headers: h));
      return res.statusCode == 200
          ? (_json(res)['data'] as Map<String, dynamic>?) ?? {}
          : {};
    } catch (_) { return {}; }
  }

  Future<Map<String, dynamic>> updateUserProfile({
    String? name, String? email, String? phone,
    String? location, String? plan, String? fcmToken,
  }) async {
    try {
      final h = await _headers();
      final p = <String, dynamic>{};
      if (name     != null) p['name']     = name;
      if (email    != null) p['email']    = email;
      if (phone    != null) p['phone']    = phone;
      if (location != null) p['location'] = location;
      if (plan     != null) p['plan']     = plan;
      if (fcmToken != null) p['fcmToken'] = fcmToken;
      if (p.isEmpty) return {};
      final res = await _req(() => _client.put(
          Uri.parse('$_base/api/auth/me'),
          headers: h,
          body:    jsonEncode(p)));
      return res.statusCode == 200 ? _json(res) : {};
    } catch (_) { return {}; }
  }

  Future<bool> checkHealth() async {
    try {
      final res = await _client
          .get(Uri.parse('$_base/api/health'), headers: {
            'ngrok-skip-browser-warning': 'true',
          })
          .timeout(const Duration(seconds: 8));
      return res.statusCode == 200;
    } catch (_) { return false; }
  }

  // ── Field normalization ────────────────────────────────────────────────────
  // Backend sends both lat/lng (best coords) AND latitude/longitude (raw).
  // We always prefer lat/lng from backend since it already picks the best
  // available coords (live vs lastKnownLocation fallback).
  Map<String, dynamic> _norm(Map<String, dynamic> m) {
    // ✅ Backend already sends best coords as lat/lng
    // Prefer those, fall back to latitude/longitude
    final double? lat = ((m['lat'] ?? m['latitude'])  as num?)?.toDouble();
    final double? lng = ((m['lng'] ?? m['longitude']) as num?)?.toDouble();

    // ✅ Validate — reject zero/invalid coords
    final bool validCoords = lat != null && lng != null &&
        !(lat == 0.0 && lng == 0.0) &&
        lat >= -90  && lat <= 90 &&
        lng >= -180 && lng <= 180;

    // ── lastKnownLocation subdocument ─────────────────────────────────────
    final lklRaw = m['lastKnownLocation'];
    Map<String, dynamic>? lkl;
    if (lklRaw is Map<String, dynamic>) {
      final double? lklLat =
          (lklRaw['latitude']  as num?)?.toDouble() ??
          (lklRaw['lat']       as num?)?.toDouble();
      final double? lklLng =
          (lklRaw['longitude'] as num?)?.toDouble() ??
          (lklRaw['lng']       as num?)?.toDouble();
      lkl = {
        ...lklRaw,
        'latitude':  lklLat,
        'longitude': lklLng,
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
      ...m,

      // ── Core identity ─────────────────────────────────────────────────────
      'id': (m['id'] ?? m['_id'] ?? m['vehicleId'] ?? '').toString(),

      // ── Best coords — what the map marker uses ────────────────────────────
      // validCoords=false means device has never moved → use null so map
      // falls back to lastKnownLocation coords instead of showing 0,0
      'lat':       validCoords ? lat : null,
      'lng':       validCoords ? lng : null,
      'latitude':  validCoords ? lat : null,
      'longitude': validCoords ? lng : null,

      // ── Driver field aliases ──────────────────────────────────────────────
      'driverName':  m['driverName']  ?? m['pocName'],
      'driverPhone': m['driverPhone'] ?? m['pocContact'],

      // ── Timestamp aliases ─────────────────────────────────────────────────
      'timestamp': m['timestamp'] ?? m['lastUpdate'],

      // ── GPS signal aliases ────────────────────────────────────────────────
      'gps':       m['gps'] ?? m['gpsSignal'] ?? true,
      'gpsSignal': m['gps'] ?? m['gpsSignal'] ?? true,

      // ── Offline-state fields ──────────────────────────────────────────────
      'isOnline':        m['isOnline']       ?? false,
      'lastOnlineAt':    m['lastOnlineAt'],
      'offlineDuration': m['offlineDuration'],

      // ── Last known location subdocument ──────────────────────────────────
      'lastKnownLocation': lkl,
    };
  }

  void initialize() {}
  void dispose() => _client.close();
}

class ApiException implements Exception {
  final String message;
  final int?   statusCode;
  const ApiException(this.message, {this.statusCode});
  @override String toString() => message;
}