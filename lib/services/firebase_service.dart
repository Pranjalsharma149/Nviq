// lib/services/firebase_service.dart
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/server_config.dart';
import 'api_service.dart';

class FirebaseService {
  static final FirebaseService _i = FirebaseService._();
  factory FirebaseService() => _i;
  FirebaseService._();

  final FirebaseAuth _auth = FirebaseAuth.instance;

  // ── Send OTP ───────────────────────────────────────────────────────────────
  Future<void> sendPhoneOtp({
    required String phoneNumber,
    required void Function(String verificationId) onCodeSent,
    required void Function(String error) onError,
  }) async {
    // Test mode — skip real Firebase
    if (ServerConfig.testMode) {
      await Future.delayed(const Duration(milliseconds: 600));
      onCodeSent('test_verification_id');
      return;
    }

    try {
      await _auth.verifyPhoneNumber(
        phoneNumber: phoneNumber,
        timeout:     const Duration(seconds: 60),
        verificationCompleted: (credential) async {
          // Auto-verified (Android only) — sign in immediately
          try {
            final cred = await _auth.signInWithCredential(credential);
            if (cred.user != null) {
              await _loginWithBackend(phone: phoneNumber, name: 'User', firebaseUid: cred.user!.uid);
            }
          } catch (_) {}
        },
        verificationFailed: (e) {
          String msg = 'Verification failed';
          if (e.code == 'invalid-phone-number') msg = 'Invalid phone number';
          if (e.code == 'too-many-requests')    msg = 'Too many attempts — try later';
          if (e.code == 'quota-exceeded')       msg = 'SMS limit reached — try later';
          onError(msg);
        },
        codeSent: (verificationId, _) => onCodeSent(verificationId),
        codeAutoRetrievalTimeout: (_) {},
      );
    } catch (e) {
      onError('Could not send OTP: ${e.toString()}');
    }
  }

  // ── Verify OTP ─────────────────────────────────────────────────────────────
  Future<Map<String, dynamic>?> verifyOtpAndLogin({
    required String verificationId,
    required String otp,
    required String phoneNumber,
  }) async {
    // Test mode
    if (ServerConfig.testMode && verificationId == 'test_verification_id') {
      if (otp != ServerConfig.testOtp) {
        throw Exception('Wrong OTP. Use ${ServerConfig.testOtp} in test mode');
      }
      return await _loginWithBackend(phone: phoneNumber, name: 'User');
    }

    // Real Firebase OTP
    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: verificationId,
        smsCode:        otp,
      );
      final cred = await _auth.signInWithCredential(credential);
      if (cred.user == null) throw Exception('Sign-in failed');

      return await _loginWithBackend(
        phone:       phoneNumber,
        name:        cred.user!.displayName ?? 'User',
        firebaseUid: cred.user!.uid,
      );
    } on FirebaseAuthException catch (e) {
      if (e.code == 'invalid-verification-code') throw Exception('Wrong OTP — please check and retry');
      if (e.code == 'session-expired')           throw Exception('OTP expired — request a new one');
      throw Exception(e.message ?? 'OTP verification failed');
    }
  }

  // ── Call backend → get JWT ─────────────────────────────────────────────────
  Future<Map<String, dynamic>?> _loginWithBackend({
    required String phone,
    required String name,
    String? firebaseUid,
  }) async {
    final base    = ServerConfig.serverUrl;
    final timeout = Duration(seconds: ServerConfig.timeoutSeconds);
    final digits  = phone.replaceAll(RegExp(r'[^\d]'), '');

    debugPrint('Logging in to: $base');

    http.Response? res;

    // 1. Try phone-login endpoint
    try {
      res = await http.post(
        Uri.parse('$base/api/auth/phone-login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'phone': phone, 'name': name, 'firebaseUid': firebaseUid}),
      ).timeout(timeout);
    } catch (_) { res = null; }

    // 2. Fallback: register then login with email/password derived from phone
    if (res == null || (res.statusCode != 200 && res.statusCode != 201)) {
      try {
        final email    = '$digits@nviq.app';
        final password = firebaseUid ?? 'nviq_$digits';

        res = await http.post(
          Uri.parse('$base/api/auth/register'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'name': name, 'email': email, 'password': password, 'phone': phone}),
        ).timeout(timeout);

        // User already exists → login instead
        if (res.statusCode == 409 || res.statusCode == 400) {
          res = await http.post(
            Uri.parse('$base/api/auth/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'email': email, 'password': password}),
          ).timeout(timeout);
        }
      } catch (e) {
        throw Exception('Cannot reach server at $base\n\nMake sure:\n• Server is running\n• Phone and server are on same network\n• Port 5000 is open');
      }
    }

    if (res != null && (res.statusCode == 200 || res.statusCode == 201)) {
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      if (body['success'] == true && body['token'] != null) {
        await ApiService.saveToken(body['token'] as String);
        // Save user info locally
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('nviq_user_phone', phone);
        debugPrint('✅ Login successful');
        return body['data'] as Map<String, dynamic>? ?? {'phone': phone};
      }
    }

    throw Exception('Login failed — server responded with ${res?.statusCode}');
  }

  Future<void> signOut() async {
    try { await _auth.signOut(); } catch (_) {}
    await ApiService.clearToken();
  }

  User? get currentUser => _auth.currentUser;
  bool  get isSignedIn  => _auth.currentUser != null;
}