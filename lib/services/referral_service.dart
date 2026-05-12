// lib/services/referral_service.dart

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../config/server_config.dart';
import 'api_service.dart';

class ReferralService {
  static String get _base => ServerConfig.serverUrl;

  static Map<String, String> _buildHeaders(String? token) => {
    'Content-Type': 'application/json',
    'ngrok-skip-browser-warning': 'true',
    if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
  };

  // ── Fetch (or auto-create) the caller's referral code ──────────────────────
  static Future<Map<String, dynamic>?> getMyReferral() async {
    try {
      final token = await ApiService.getToken();   // now returns String?

      if (token == null || token.isEmpty) {
        debugPrint('❌ ReferralService.getMyReferral: no token — user not logged in?');
        return null;
      }
      debugPrint('🎫 ReferralService.getMyReferral — token ok (${token.length} chars)');

      final uri = Uri.parse('$_base/api/referral/my');
      debugPrint('🌐 GET $uri');

      final res = await http
          .get(uri, headers: _buildHeaders(token))
          .timeout(const Duration(seconds: 20));

      debugPrint('📡 Response ${res.statusCode}: ${res.body}');

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        if (data['success'] == true) return data;
      }
      return null;
    } catch (e, st) {
      debugPrint('❌ getMyReferral error: $e\n$st');
      return null;
    }
  }

  // ── Validate a code entered by a new user (no auth needed) ────────────────
  static Future<Map<String, dynamic>> validateCode(String code) async {
    try {
      final uri = Uri.parse(
          '$_base/api/referral/validate/${Uri.encodeComponent(code)}');
      debugPrint('🌐 GET $uri');

      final res = await http
          .get(uri, headers: _buildHeaders(null))
          .timeout(const Duration(seconds: 10));

      debugPrint('📡 Validate ${res.statusCode}: ${res.body}');
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('❌ validateCode error: $e');
      return {'success': false, 'valid': false, 'message': 'Network error'};
    }
  }

  // ── Credit a referrer after the new user finishes OTP login ───────────────
  // NOTE: call this AFTER ApiService.saveToken() has completed.
  static Future<bool> applyReferralCode(String code, String phone) async {
    try {
      final token = await ApiService.getToken();   // now returns String?

      if (token == null || token.isEmpty) {
        debugPrint('❌ applyReferralCode: no token — cannot apply referral');
        return false;
      }

      final uri = Uri.parse('$_base/api/referral/apply');
      debugPrint('🌐 POST $uri — code: $code');

      final res = await http
          .post(
            uri,
            headers: _buildHeaders(token),
            body: jsonEncode({'code': code, 'phone': phone}),
          )
          .timeout(const Duration(seconds: 10));

      debugPrint('📡 Apply ${res.statusCode}: ${res.body}');
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      return data['success'] == true;
    } catch (e) {
      debugPrint('❌ applyReferralCode error: $e');
      return false;
    }
  }
}