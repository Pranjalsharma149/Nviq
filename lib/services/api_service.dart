// lib/services/api_service.dart
// ═════════════════════════════════════════════════════════════════════════════
// NVIQ Fleet Tracking API Service
//
// 🔧 KEY FIXES IN THIS VERSION:
//   1. UNIFIED TOKEN STORAGE — was using 'nviq_token' here but 'auth_token'
//      in login_screen.dart, causing tokens to get out of sync and leaving
//      stale tokens behind on logout. Now reads/writes BOTH keys safely.
//   2. CENTRAL 401 HANDLER — every API call now detects expired/invalid
//      tokens and triggers a single, debounced navigation back to login.
//      No more silent failures where the user sees an empty dashboard
//      with no idea their session expired.
//   3. ApiService.onAuthFailure callback — register this from main.dart
//      to navigate back to login screen automatically.
//
// (All other existing functionality preserved.)
// ═════════════════════════════════════════════════════════════════════════════

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show min;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/vehicle_model.dart';
import '../models/alert_model.dart';
import '../config/server_config.dart';

// ─────────────────────────────────────────────────────────────────────────────
// ApiService
// ─────────────────────────────────────────────────────────────────────────────
class ApiService {
  static final ApiService _i = ApiService._();
  factory ApiService() => _i;
  ApiService._();

  static String get baseUrl => ServerConfig.serverUrl;
  static String get _base   => baseUrl;

  static const _timeout = Duration(seconds: ServerConfig.timeoutSeconds);
  final http.Client _client = http.Client();

  // ═══════════════════════════════════════════════════════════════════════════
  // 🔧 FIX #1: UNIFIED TOKEN STORAGE
  // Both 'nviq_token' (this file's old key) and 'auth_token' (login_screen's
  // key) are read on getToken() and written on saveToken(). This means no
  // matter where the token gets cleared, the app stays consistent.
  // ═══════════════════════════════════════════════════════════════════════════
  static const _kTokenPrimary = 'auth_token';   // canonical key
  static const _kTokenLegacy  = 'nviq_token';   // backwards compat

  static Future<String?> getToken() async {
    try {
      final p = await SharedPreferences.getInstance();
      // Prefer primary key, fall back to legacy
      final token = p.getString(_kTokenPrimary) ?? p.getString(_kTokenLegacy);
      return (token != null && token.isNotEmpty) ? token : null;
    } catch (e) {
      debugPrint('getToken error: $e');
      return null;
    }
  }

  static Future<void> saveToken(String token) async {
    final p = await SharedPreferences.getInstance();
    // Write to both so login_screen and api_service stay in sync
    await p.setString(_kTokenPrimary, token);
    await p.setString(_kTokenLegacy,  token);
    debugPrint('💾 Token saved (${token.length} chars)');
  }

  static Future<void> clearToken() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_kTokenPrimary);
    await p.remove(_kTokenLegacy);
    debugPrint('🗑️ Token cleared (both keys)');
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // 🔧 FIX #2: CENTRAL 401 HANDLER
  //
  // Register this callback from main.dart so we can navigate to login when
  // any API call returns 401. Debounced so 10 simultaneous calls returning
  // 401 don't fire 10 navigation events.
  //
  //   ApiService.onAuthFailure = () {
  //     navigatorKey.currentState?.pushNamedAndRemoveUntil('/login', (_) => false);
  //   };
  // ═══════════════════════════════════════════════════════════════════════════
  static void Function()? onAuthFailure;
  static DateTime? _lastAuthFailure;

  static Future<void> _handleAuthFailure() async {
    // Debounce: ignore if we just fired one within the last 3 seconds
    final now = DateTime.now();
    if (_lastAuthFailure != null &&
        now.difference(_lastAuthFailure!).inSeconds < 3) {
      return;
    }
    _lastAuthFailure = now;

    debugPrint('🔒 Auth failure — clearing token and notifying app');

    // Clear ONLY the token. Keep user_phone and pin_setup_complete so
    // re-auth is smooth (user lands on OTP with phone pre-filled, then
    // back to PIN screen — they don't have to re-setup their PIN).
    await clearToken();

    // Fire the callback if registered
    try {
      onAuthFailure?.call();
    } catch (e) {
      debugPrint('onAuthFailure callback error: $e');
    }
  }

  // ── Headers ────────────────────────────────────────────────────────────────
  Future<Map<String, String>> _headers() async {
    final token = await getToken() ?? '';
    return {
      'Content-Type':               'application/json',
      'Accept':                     'application/json',
      'Authorization':              'Bearer $token',
      'ngrok-skip-browser-warning': 'true',
    };
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Core request with retry + auth failure detection
  // ═══════════════════════════════════════════════════════════════════════════
  Future<http.Response> _req(Future<http.Response> Function() fn) async {
    for (int i = 0; i <= 2; i++) {
      try {
        final res = await fn().timeout(_timeout);

        // 🔧 Auth failure detection — fire ONCE per session
        if (res.statusCode == 401) {
          // ignore: unawaited_futures
          _handleAuthFailure();
          return res; // still return so individual methods can decide what to do
        }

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
      throw ApiException('Invalid server response', statusCode: res.statusCode);
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // DAILY ANALYTICS
  // ═══════════════════════════════════════════════════════════════════════════

  Future<Map<String, DailyAnalytics>> fetchTodayAnalytics() async {
    try {
      final h     = await _headers();
      final today = DateFormat('yyyy-MM-dd').format(DateTime.now());

      final uri = Uri.parse('$_base/api/analytics/daily')
          .replace(queryParameters: {'date': today});

      final res = await _req(() => _client.get(uri, headers: h));

      if (res.statusCode == 401) {
        debugPrint('fetchTodayAnalytics: ❌ 401 (auth handler fired)');
        return {};
      }

      final body = _json(res);
      if (body['success'] != true) return {};

      final data   = body['data'];
      final result = <String, DailyAnalytics>{};

      if (data is List) {
        for (final item in data) {
          if (item is! Map<String, dynamic>) continue;
          try {
            final a   = DailyAnalytics.fromMap(item);
            final vid = item['vehicleId']?.toString() ?? '';
            if (vid.isNotEmpty) result[vid] = a;
          } catch (e) {
            debugPrint('fetchTodayAnalytics: parse error: $e');
          }
        }
      } else if (data is Map<String, dynamic>) {
        try {
          final a   = DailyAnalytics.fromMap(data);
          final vid = data['vehicleId']?.toString() ?? '';
          if (vid.isNotEmpty) result[vid] = a;
        } catch (e) {
          debugPrint('fetchTodayAnalytics: parse error: $e');
        }
      }

      debugPrint('fetchTodayAnalytics: ✅ got ${result.length} vehicle analytics');
      return result;
    } catch (e) {
      debugPrint('fetchTodayAnalytics: ❌ $e');
      return {};
    }
  }

  Future<DailyAnalytics?> fetchVehicleAnalytics({
    required String   vehicleId,
    required DateTime date,
  }) async {
    try {
      final h       = await _headers();
      final dateStr = DateFormat('yyyy-MM-dd').format(date);

      final uri = Uri.parse('$_base/api/analytics/daily')
          .replace(queryParameters: {
        'vehicleId': vehicleId,
        'date':      dateStr,
      });

      final res = await _req(() => _client.get(uri, headers: h));
      if (res.statusCode == 401) return null;

      final body = _json(res);
      if (body['success'] == true) {
        final data = body['data'];
        if (data is Map<String, dynamic>) return DailyAnalytics.fromMap(data);
        if (data is List && data.isNotEmpty) {
          return DailyAnalytics.fromMap(data.first as Map<String, dynamic>);
        }
      }
      return null;
    } catch (e) {
      debugPrint('fetchVehicleAnalytics: ❌ $e');
      return null;
    }
  }

  Future<List<DailyAnalytics>> fetchAnalyticsRange({
    required String   vehicleId,
    required DateTime from,
    required DateTime to,
  }) async {
    try {
      final h   = await _headers();
      final uri = Uri.parse('$_base/api/analytics/daily/range')
          .replace(queryParameters: {
        'vehicleId': vehicleId,
        'from':      DateFormat('yyyy-MM-dd').format(from),
        'to':        DateFormat('yyyy-MM-dd').format(to),
      });

      final res = await _req(() => _client.get(uri, headers: h));
      if (res.statusCode == 401) return [];

      final body = _json(res);
      if (body['success'] == true && body['data'] is List) {
        return (body['data'] as List)
            .whereType<Map<String, dynamic>>()
            .map((m) => DailyAnalytics.fromMap(m))
            .toList();
      }
      return [];
    } catch (e) {
      debugPrint('fetchAnalyticsRange: ❌ $e');
      return [];
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // VEHICLES
  // ═══════════════════════════════════════════════════════════════════════════

  Future<List<VehicleModel>> fetchLiveVehicles({String ownerId = ''}) async {
    try {
      final h = await _headers();

      final params = <String, String>{};
      if (ownerId.isNotEmpty) params['ownerId'] = ownerId;

      final uri = Uri.parse('$_base/api/tracking/live')
          .replace(queryParameters: params.isEmpty ? null : params);

      final res = await _req(() => _client.get(uri, headers: h));

      debugPrint('fetchLiveVehicles: status=${res.statusCode} '
          'ownerId=$ownerId '
          'body=${res.body.substring(0, min(300, res.body.length))}');

      if (res.statusCode == 401) {
        debugPrint('fetchLiveVehicles: ❌ 401 (auth handler fired)');
        return [];
      }

      final body = _json(res);
      if (body['success'] != true) {
        debugPrint('fetchLiveVehicles: ❌ success=false message=${body['message']}');
        return [];
      }

      final list = body['data'] as List? ?? [];
      debugPrint('fetchLiveVehicles: ✅ got ${list.length} vehicles for ownerId=$ownerId');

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
        if (data['ownerId'] != null) 'ownerId': data['ownerId'],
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
      if (res.statusCode == 401) return false;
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
      if (res.statusCode == 401) return false;
      return _json(res)['success'] == true;
    } catch (_) { return false; }
  }

  Future<bool> deleteVehicle(String id) async {
    try {
      final h   = await _headers();
      final res = await _req(() =>
          _client.delete(Uri.parse('$_base/api/vehicles/$id'), headers: h));
      if (res.statusCode == 401) return false;
      return _json(res)['success'] == true;
    } catch (_) { return false; }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // ALERTS
  // ═══════════════════════════════════════════════════════════════════════════

  Future<List<AlertModel>> fetchAlerts({
    int    limit   = 50,
    String ownerId = '',
  }) async {
    try {
      final h = await _headers();

      final params = <String, String>{'limit': '$limit'};
      if (ownerId.isNotEmpty) params['ownerId'] = ownerId;

      final uri = Uri.parse('$_base/api/alerts')
          .replace(queryParameters: params);

      final res  = await _req(() => _client.get(uri, headers: h));
      if (res.statusCode == 401) return [];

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
      if (res.statusCode == 401) return false;
      return _json(res)['success'] == true;
    } catch (_) { return false; }
  }

  Future<bool> acknowledgeAllAlerts() async {
    try {
      final h   = await _headers();
      final res = await _req(() => _client.put(
          Uri.parse('$_base/api/alerts/acknowledge-all'), headers: h));
      if (res.statusCode == 401) return false;
      return _json(res)['success'] == true;
    } catch (_) { return false; }
  }

  Future<int> fetchUnreadAlertCount() async {
    try {
      final h   = await _headers();
      final res = await _req(() =>
          _client.get(Uri.parse('$_base/api/alerts/unread-count'), headers: h));
      if (res.statusCode == 401) return 0;
      return (_json(res)['count'] as num?)?.toInt() ?? 0;
    } catch (_) { return 0; }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // REFERRAL
  // ═══════════════════════════════════════════════════════════════════════════

  Future<String> fetchReferralCode() async {
    try {
      final h   = await _headers();
      final res = await _req(() =>
          _client.get(Uri.parse('$_base/api/referral/my'), headers: h));

      if (res.statusCode == 200) {
        final body = _json(res);
        if (body['success'] == true) {
          final code = body['code'] as String?;
          if (code != null && code.isNotEmpty) {
            debugPrint('fetchReferralCode: ✅ $code');
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('nviq_referral_code', code);
            return code;
          }
        }
      }
    } catch (e) {
      debugPrint('fetchReferralCode: ❌ $e');
    }

    return _localReferralCode();
  }

  Future<int> fetchReferralCount() async {
    try {
      final h   = await _headers();
      final res = await _req(() =>
          _client.get(Uri.parse('$_base/api/referral/my'), headers: h));

      if (res.statusCode == 200) {
        final body = _json(res);
        if (body['success'] == true) {
          return (body['totalReferrals'] as num?)?.toInt() ?? 0;
        }
      }
    } catch (e) {
      debugPrint('fetchReferralCount: ❌ $e');
    }
    return 0;
  }

  Future<String?> validateReferralCode(String code) async {
    try {
      final normalised = code.trim().toUpperCase();
      if (normalised.isEmpty) return null;

      final res = await _client
          .get(
            Uri.parse('$_base/api/referral/validate/$normalised'),
            headers: {'ngrok-skip-browser-warning': 'true'},
          )
          .timeout(_timeout);

      if (res.statusCode == 200) {
        final body = _json(res);
        if (body['success'] == true && body['valid'] == true) {
          return (body['referrerName'] as String?) ?? 'A friend';
        }
      }
    } catch (e) {
      debugPrint('validateReferralCode: ❌ $e');
    }
    return null;
  }

  Future<bool> applyReferralCode({
    required String code,
    String? phone,
  }) async {
    try {
      final h   = await _headers();
      final res = await _req(() => _client.post(
            Uri.parse('$_base/api/referral/apply'),
            headers: h,
            body:    jsonEncode({'code': code.trim().toUpperCase(), 'phone': phone ?? ''}),
          ));
      if (res.statusCode == 401) return false;
      final body = _json(res);
      debugPrint('applyReferralCode: ${body['message']}');
      return body['success'] == true;
    } catch (e) {
      debugPrint('applyReferralCode: ❌ $e');
      return false;
    }
  }

  Future<String> _localReferralCode() async {
    try {
      final prefs  = await SharedPreferences.getInstance();
      final cached = prefs.getString('nviq_referral_code');
      if (cached != null && cached.isNotEmpty) return cached;

      final nviqId = prefs.getString('nviq_user_id') ?? '';
      final code   = nviqId.isNotEmpty
          ? 'NVIQ-${nviqId.replaceFirst('NV', '').toUpperCase()}'
          : 'NVIQ-${DateTime.now().millisecondsSinceEpoch % 100000}';

      await prefs.setString('nviq_referral_code', code);
      return code;
    } catch (_) {
      return 'NVIQ-GUEST';
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // PROFILE
  // ═══════════════════════════════════════════════════════════════════════════

  Future<Map<String, dynamic>> fetchUserProfile() async {
    try {
      final h   = await _headers();
      final res = await _req(() => _client.get(Uri.parse('$_base/api/auth/me'), headers: h));
      if (res.statusCode == 200) {
        final body = _json(res);
        if (body['success'] == true) return body['data'] as Map<String, dynamic>? ?? {};
      }
      return {};
    } catch (_) { return {}; }
  }

  Future<Map<String, dynamic>> updateUserProfile({
    String? name,
    String? email,
    String? phone,
    String? location,
    String? avatar,
    String? fcmToken,
  }) async {
    try {
      final h = await _headers();
      final p = <String, dynamic>{};
      if (name     != null) p['name']     = name;
      if (email    != null) p['email']    = email;
      if (phone    != null) p['phone']    = phone;
      if (location != null) p['location'] = location;
      if (avatar   != null) p['avatar']   = avatar;
      if (fcmToken != null) p['fcmToken'] = fcmToken;
      if (p.isEmpty) return {};
      final res = await _req(() => _client.put(
          Uri.parse('$_base/api/auth/me'),
          headers: h,
          body:    jsonEncode(p)));
      if (res.statusCode == 200) {
        final body = _json(res);
        return body['success'] == true ? (body['data'] as Map<String, dynamic>? ?? {}) : {};
      }
      final body = _json(res);
      throw ApiException(body['message'] as String? ?? 'Profile update failed', statusCode: res.statusCode);
    } catch (e) {
      if (e is ApiException) rethrow;
      debugPrint('updateUserProfile: ❌ $e');
      return {};
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // ONBOARDING
  // ═══════════════════════════════════════════════════════════════════════════

  Future<Map<String, dynamic>> fetchOnboardingStatus() async {
    try {
      final h   = await _headers();
      final res = await _req(() => _client.get(Uri.parse('$_base/api/onboarding/status'), headers: h));
      if (res.statusCode == 200) {
        final body = _json(res);
        if (body['success'] == true) return body['data'] as Map<String, dynamic>? ?? {};
      }
      return {};
    } catch (e) {
      debugPrint('fetchOnboardingStatus: ❌ $e');
      return {};
    }
  }

  Future<Map<String, dynamic>> saveOnboardingStep1({
    required String firstName,
    required String lastName,
    required String email,
    required String company,
    required String role,
  }) async {
    final h   = await _headers();
    final res = await _req(() => _client.put(
      Uri.parse('$_base/api/onboarding/step1'),
      headers: h,
      body: jsonEncode({'firstName': firstName, 'lastName': lastName, 'email': email, 'company': company, 'role': role}),
    ));
    final body = _json(res);
    if (res.statusCode == 200 && body['success'] == true) return body['data'] as Map<String, dynamic>? ?? {};
    throw ApiException(body['message'] as String? ?? 'Failed to save profile', statusCode: res.statusCode);
  }

  Future<Map<String, dynamic>> saveOnboardingStep2({
    required String       fleetSize,
    required List<String> vehicleTypes,
  }) async {
    final h   = await _headers();
    final res = await _req(() => _client.put(
      Uri.parse('$_base/api/onboarding/step2'),
      headers: h,
      body: jsonEncode({'fleetSize': fleetSize, 'vehicleTypes': vehicleTypes}),
    ));
    final body = _json(res);
    if (res.statusCode == 200 && body['success'] == true) return body['data'] as Map<String, dynamic>? ?? {};
    throw ApiException(body['message'] as String? ?? 'Failed to save fleet info', statusCode: res.statusCode);
  }

  Future<void> completeOnboarding({String? fleetId}) async {
    try {
      final h    = await _headers();
      final body = <String, dynamic>{};
      if (fleetId != null && fleetId.isNotEmpty) body['fleetId'] = fleetId;
      await _req(() => _client.put(
        Uri.parse('$_base/api/onboarding/step3'),
        headers: h,
        body: jsonEncode(body),
      ));
    } catch (e) {
      debugPrint('completeOnboarding: ❌ $e');
    }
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

  // ═══════════════════════════════════════════════════════════════════════════
  // TRIPS
  // ═══════════════════════════════════════════════════════════════════════════

  Future<Map<String, dynamic>?> createTrip({
    required String vehicleId,
    Map<String, dynamic>? startLocation,
    double? fuelStart,
  }) async {
    try {
      final h       = await _headers();
      final payload = <String, dynamic>{
        'vehicleId': vehicleId,
        if (startLocation != null) 'startLocation': startLocation,
        if (fuelStart     != null) 'fuelStart':     fuelStart,
      };

      final res = await _req(() => _client.post(
        Uri.parse('$_base/api/trips'),
        headers: h,
        body:    jsonEncode(payload),
      ));
      if (res.statusCode == 401) return null;
      final body = _json(res);
      if (body['success'] == true) {
        debugPrint('createTrip: ✅ trip created ${body['data']['id']}');
        return body['data'] as Map<String, dynamic>;
      }
      debugPrint('createTrip: ❌ ${body['message']}');
      return null;
    } catch (e) {
      debugPrint('createTrip: ❌ $e');
      return null;
    }
  }

  Future<Map<String, dynamic>?> endTrip({
    required String tripId,
    double? totalDistance,
    double? maxSpeed,
    double? avgSpeed,
    Map<String, dynamic>? endLocation,
    double? fuelEnd,
    int?    idleTime,
    int?    alertCount,
  }) async {
    try {
      final h       = await _headers();
      final payload = <String, dynamic>{
        if (totalDistance != null) 'totalDistance': totalDistance,
        if (maxSpeed      != null) 'maxSpeed':      maxSpeed,
        if (avgSpeed      != null) 'avgSpeed':      avgSpeed,
        if (endLocation   != null) 'endLocation':   endLocation,
        if (fuelEnd       != null) 'fuelEnd':       fuelEnd,
        if (idleTime      != null) 'idleTime':      idleTime,
        if (alertCount    != null) 'alertCount':    alertCount,
      };

      final res = await _req(() => _client.put(
        Uri.parse('$_base/api/trips/$tripId/end'),
        headers: h,
        body:    jsonEncode(payload),
      ));
      if (res.statusCode == 401) return null;
      final body = _json(res);
      if (body['success'] == true) {
        debugPrint('endTrip: ✅ trip $tripId ended');
        return body['data'] as Map<String, dynamic>;
      }
      debugPrint('endTrip: ❌ ${body['message']}');
      return null;
    } catch (e) {
      debugPrint('endTrip: ❌ $e');
      return null;
    }
  }

  Future<Map<String, dynamic>> fetchTrips({
    String  period    = 'today',
    String? vehicleId,
    int     page      = 1,
    int     limit     = 20,
    bool?   completed,
  }) async {
    try {
      final h      = await _headers();
      final params = <String, String>{
        'period': period,
        'page':   '$page',
        'limit':  '$limit',
        if (vehicleId != null) 'vehicleId': vehicleId,
        if (completed != null) 'completed': '$completed',
      };

      final uri  = Uri.parse('$_base/api/trips').replace(queryParameters: params);
      final res  = await _req(() => _client.get(uri, headers: h));
      if (res.statusCode == 401) return {'trips': [], 'pagination': {}};
      final body = _json(res);

      if (body['success'] == true) {
        return body['data'] as Map<String, dynamic>? ?? {};
      }
      return {'trips': [], 'pagination': {}};
    } catch (e) {
      debugPrint('fetchTrips: ❌ $e');
      return {'trips': [], 'pagination': {}};
    }
  }

  Future<Map<String, dynamic>> fetchAnalyticsSummary({
    String  period    = 'today',
    String? vehicleId,
  }) async {
    try {
      final h      = await _headers();
      final params = <String, String>{
        'period': period,
        if (vehicleId != null) 'vehicleId': vehicleId,
      };

      final uri  = Uri.parse('$_base/api/trips/analytics/summary')
          .replace(queryParameters: params);
      final res  = await _req(() => _client.get(uri, headers: h));
      if (res.statusCode == 401) return _emptySummary(period);
      final body = _json(res);

      if (body['success'] == true) {
        return body['data'] as Map<String, dynamic>? ?? {};
      }
      return _emptySummary(period);
    } catch (e) {
      debugPrint('fetchAnalyticsSummary: ❌ $e');
      return _emptySummary(period);
    }
  }

  Future<List<Map<String, dynamic>>> fetchVehicleBreakdown({
    String period = 'today',
  }) async {
    try {
      final h   = await _headers();
      final uri = Uri.parse('$_base/api/trips/analytics/vehicles')
          .replace(queryParameters: {'period': period});
      final res  = await _req(() => _client.get(uri, headers: h));
      if (res.statusCode == 401) return [];
      final body = _json(res);

      if (body['success'] == true) {
        return (body['data'] as List? ?? [])
            .whereType<Map<String, dynamic>>()
            .toList();
      }
      return [];
    } catch (e) {
      debugPrint('fetchVehicleBreakdown: ❌ $e');
      return [];
    }
  }

  Future<Map<String, dynamic>?> fetchTrip(String tripId) async {
    try {
      final h   = await _headers();
      final res = await _req(() =>
          _client.get(Uri.parse('$_base/api/trips/$tripId'), headers: h));
      if (res.statusCode == 401) return null;
      final body = _json(res);
      return body['success'] == true
          ? body['data'] as Map<String, dynamic>
          : null;
    } catch (e) {
      debugPrint('fetchTrip: ❌ $e');
      return null;
    }
  }

  Future<dynamic> fetchTripHistory(String id, DateTime date) async {
    try {
      final h      = await _headers();
      final params = <String, String>{
        'vehicleId': id,
        'date':      date.toIso8601String().substring(0, 10),
      };
      final uri  = Uri.parse('$_base/api/trips/history')
          .replace(queryParameters: params);
      final res  = await _req(() => _client.get(uri, headers: h));
      if (res.statusCode == 401) return null;
      final body = _json(res);
      return body['success'] == true ? body['data'] : null;
    } catch (e) {
      debugPrint('fetchTripHistory: ❌ $e');
      return null;
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TRIP PLAYBACK
  // ═══════════════════════════════════════════════════════════════════════════

  Future<List<Map<String, dynamic>>> fetchTripPoints({
    required String vehicleId,
    required DateTime date,
  }) async {
    try {
      final h             = await _headers();
      final formattedDate = DateFormat('yyyy-MM-dd').format(date);

      final uri = Uri.parse('$_base/api/trips/points').replace(queryParameters: {
        'vehicleId': vehicleId,
        'date':      formattedDate,
      });

      final res = await _req(() => _client.get(uri, headers: h));

      if (res.statusCode == 200) {
        final data   = _json(res);
        final points = (data['data'] as List?)?.cast<Map<String, dynamic>>() ?? [];
        debugPrint('fetchTripPoints: ✅ ${points.length} points for $vehicleId on $formattedDate');
        return points;
      }
      debugPrint('fetchTripPoints: ❌ ${res.statusCode}');
      return [];
    } on SocketException {
      debugPrint('fetchTripPoints: ❌ Network error');
      return [];
    } catch (e) {
      debugPrint('fetchTripPoints error: $e');
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> fetchTripPlaybackData({
    required String vehicleId,
    required DateTime date,
    int samplingIntervalSeconds = 5,
  }) async {
    try {
      final h             = await _headers();
      final formattedDate = DateFormat('yyyy-MM-dd').format(date);

      final uri = Uri.parse('$_base/api/trips/playback').replace(queryParameters: {
        'vehicleId': vehicleId,
        'date':      formattedDate,
        'interval':  '$samplingIntervalSeconds',
      });

      final res = await _req(() => _client.get(uri, headers: h));

      if (res.statusCode == 200) {
        final data   = _json(res);
        final points = (data['data'] as List?)?.cast<Map<String, dynamic>>() ?? [];
        debugPrint('fetchTripPlaybackData: ✅ ${points.length} sampled points');
        return points;
      }
      return [];
    } catch (e) {
      debugPrint('fetchTripPlaybackData error: $e');
      return [];
    }
  }

  Future<Map<String, dynamic>?> fetchTripSummary({
    required String vehicleId,
    required DateTime date,
  }) async {
    try {
      final h             = await _headers();
      final formattedDate = DateFormat('yyyy-MM-dd').format(date);

      final uri = Uri.parse('$_base/api/trips/summary').replace(queryParameters: {
        'vehicleId': vehicleId,
        'date':      formattedDate,
      });

      final res = await _req(() => _client.get(uri, headers: h));

      if (res.statusCode == 200) {
        final data = _json(res);
        return (data['data'] as Map<String, dynamic>?);
      }
      return null;
    } catch (e) {
      debugPrint('fetchTripSummary error: $e');
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> fetchTripEvents({
    required String vehicleId,
    required DateTime date,
    String? eventType,
  }) async {
    try {
      final h             = await _headers();
      final formattedDate = DateFormat('yyyy-MM-dd').format(date);

      final queryParams = <String, String>{
        'vehicleId': vehicleId,
        'date':      formattedDate,
      };
      if (eventType != null) queryParams['type'] = eventType;

      final uri = Uri.parse('$_base/api/trips/events')
          .replace(queryParameters: queryParams);

      final res = await _req(() => _client.get(uri, headers: h));

      if (res.statusCode == 200) {
        final data = _json(res);
        return (data['data'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      }
      return [];
    } catch (e) {
      debugPrint('fetchTripEvents error: $e');
      return [];
    }
  }

  Future<List<DateTime>> fetchTripDates({
    required String vehicleId,
    required int    year,
    required int    month,
  }) async {
    try {
      final h   = await _headers();
      final uri = Uri.parse('$_base/api/trips/dates').replace(queryParameters: {
        'vehicleId': vehicleId,
        'year':      '$year',
        'month':     '$month',
      });

      final res = await _req(() => _client.get(uri, headers: h));

      if (res.statusCode == 200) {
        final data  = _json(res);
        final dates = (data['data'] as List?)
            ?.map((d) => DateTime.parse(d.toString()))
            .toList() ?? [];
        debugPrint('fetchTripDates: ✅ ${dates.length} trip dates for $month/$year');
        return dates;
      }
      return [];
    } catch (e) {
      debugPrint('fetchTripDates error: $e');
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> fetchWanwayGpsRecords({
    required String vehicleId,
    required String imei,
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    try {
      final h        = await _headers();
      final startStr = DateFormat('yyyy-MM-dd HH:mm:ss').format(startDate);
      final endStr   = DateFormat('yyyy-MM-dd HH:mm:ss').format(endDate);

      final uri = Uri.parse('$_base/api/gps/records').replace(queryParameters: {
        'vehicleId': vehicleId,
        'imei':      imei,
        'startTime': startStr,
        'endTime':   endStr,
      });

      final res = await _req(() => _client.get(uri, headers: h));

      if (res.statusCode == 200) {
        final data = _json(res);
        return (data['data'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      }
      return [];
    } catch (e) {
      debugPrint('fetchWanwayGpsRecords error: $e');
      return [];
    }
  }

  // ── Empty summary fallback ─────────────────────────────────────────────────
  Map<String, dynamic> _emptySummary(String period) => {
    'period':           period,
    'totalTrips':       0,
    'totalDistanceKm':  0,
    'totalDurationMin': 0,
    'totalIdleMin':     0,
    'totalFuel':        0,
    'totalAlerts':      0,
    'avgSpeed':         0,
    'maxSpeed':         0,
    'fuelEfficiency':   0,
    'activeTrips':      0,
  };

  // ═══════════════════════════════════════════════════════════════════════════
  // FIELD NORMALIZATION
  // ═══════════════════════════════════════════════════════════════════════════
  Map<String, dynamic> _norm(Map<String, dynamic> m) {
    double? lat = ((m['lat'] ?? m['latitude'])  as num?)?.toDouble();
    double? lng = ((m['lng'] ?? m['longitude']) as num?)?.toDouble();

    final bool validCoords = lat != null && lng != null &&
        !(lat == 0.0 && lng == 0.0) &&
        lat >= -90  && lat <= 90 &&
        lng >= -180 && lng <= 180;

    final lklRaw = m['lastKnownLocation'];
    Map<String, dynamic>? lkl;
    if (lklRaw is Map<String, dynamic>) {
      final lklLat =
          (lklRaw['latitude']  as num?)?.toDouble() ??
          (lklRaw['lat']       as num?)?.toDouble();
      final lklLng =
          (lklRaw['longitude'] as num?)?.toDouble() ??
          (lklRaw['lng']       as num?)?.toDouble();

      lkl = {
        ...lklRaw,
        'latitude':  lklLat,
        'longitude': lklLng,
        'speed':     (lklRaw['speed']    as num?)?.toDouble(),
        'heading':   (lklRaw['heading']  ?? lklRaw['course'] as num?)?.toDouble(),
        'altitude':  (lklRaw['altitude'] as num?)?.toDouble(),
        'voltage':   (lklRaw['voltage']  as num?)?.toDouble(),
        'odometer':  (lklRaw['odometer'] ?? lklRaw['mileage'] as num?)?.toDouble(),
        'address':   (lklRaw['address'] ?? lklRaw['positionDetail']) as String?,
        'timestamp': (lklRaw['timestamp'] ?? lklRaw['lastTime']) as String?,
      };
    }

    return {
      ...m,
      'id':        (m['id'] ?? m['_id'] ?? m['vehicleId'] ?? '').toString(),
      'lat':       validCoords ? lat : null,
      'lng':       validCoords ? lng : null,
      'latitude':  validCoords ? lat : null,
      'longitude': validCoords ? lng : null,
      'driverName':        m['driverName']  ?? m['pocName'],
      'driverPhone':       m['driverPhone'] ?? m['pocContact'],
      'timestamp':         m['timestamp']   ?? m['lastUpdate'],
      'gps':               m['gps']         ?? m['gpsSignal'] ?? true,
      'gpsSignal':         m['gps']         ?? m['gpsSignal'] ?? true,
      'isOnline':          m['isOnline']    ?? false,
      'lastOnlineAt':      m['lastOnlineAt'],
      'offlineDuration':   m['offlineDuration'],
      'formattedLocation': m['formattedLocation']
                        ?? m['address']
                        ?? m['positionDetail']
                        ?? m['location'],
      'location':          m['location'] ?? m['address'],
      'lastKnownLocation': lkl,
    };
  }

  // ── Misc ───────────────────────────────────────────────────────────────────
  void initialize() {}
  void dispose() => _client.close();
  Future<void> sendCommand(String id, String s) async {}

  Future<DailyAnalytics?> fetchMileageReport(String vehicleId, DateTime date) =>
      fetchVehicleAnalytics(vehicleId: vehicleId, date: date);

  Future<Object?> fetchDeviceInfo(String vehicleId) async {
    try {
      final h   = await _headers();
      final res = await _req(() =>
          _client.get(Uri.parse('$_base/api/vehicles/$vehicleId'), headers: h));
      if (res.statusCode == 200) {
        final body = _json(res);
        return body['success'] == true ? body['data'] : null;
      }
      return null;
    } catch (_) { return null; }
  }

  Future<void> deleteTrip(String bId) async {}
}

// ─────────────────────────────────────────────────────────────────────────────
class ApiException implements Exception {
  final String message;
  final int?   statusCode;
  const ApiException(this.message, {this.statusCode});
  @override
  String toString() => message;
}