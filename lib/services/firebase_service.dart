// lib/services/firebase_service.dart
//
// NVIQ Fleet — Firebase Authentication Service
//
// ✅ Features:
//   1. Real Firebase OTP verification
//   2. Test mode for development
//   3. Fallback email/password registration
//   4. Backend JWT token exchange
//   5. Error handling with user-friendly messages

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

  // ── Configuration ─────────────────────────────────────────────────────
  static const int otpTimeoutSeconds = 60;

  // ══════════════════════════════════════════════════════════════════════
  // SEND OTP
  // ══════════════════════════════════════════════════════════════════════
  
  /// Send OTP to phone number via Firebase.
  /// 
  /// Parameters:
  /// - phoneNumber: Full phone number (e.g., '+919876543210')
  /// - onCodeSent: Callback with verification ID
  /// - onError: Callback with error message
  Future<void> sendPhoneOtp({
    required String phoneNumber,
    required void Function(String verificationId) onCodeSent,
    required void Function(String error) onError,
  }) async {
    // ── Test mode (development) ────────────────────────────────────────
    if (ServerConfig.testMode) {
      debugPrint('🧪 TEST MODE: OTP sending skipped');
      await Future.delayed(const Duration(milliseconds: 600));
      onCodeSent('test_verification_id_${DateTime.now().millisecondsSinceEpoch}');
      return;
    }

    try {
      debugPrint('📱 Sending OTP to: $phoneNumber');

      await _auth.verifyPhoneNumber(
        phoneNumber: phoneNumber,
        timeout: const Duration(seconds: otpTimeoutSeconds),
        
        // ── Auto-verification (Android only) ──────────────────────────
        verificationCompleted: (PhoneAuthCredential credential) async {
          debugPrint('✅ Auto-verified (Android)');
          try {
            final userCredential = await _auth.signInWithCredential(credential);
            if (userCredential.user != null) {
              debugPrint('✅ Auto sign-in successful');
            }
          } catch (e) {
            debugPrint('❌ Auto sign-in failed: $e');
          }
        },
        
        // ── OTP sent successfully ──────────────────────────────────────
        codeSent: (String verificationId, int? resendToken) {
          debugPrint('✅ OTP sent. Verification ID: ${verificationId.substring(0, 20)}...');
          onCodeSent(verificationId);
        },
        
        // ── Verification failed ────────────────────────────────────────
        verificationFailed: (FirebaseAuthException e) {
          debugPrint('❌ Verification failed: ${e.code} - ${e.message}');
          
          String errorMsg;
          switch (e.code) {
            case 'invalid-phone-number':
              errorMsg = 'Invalid phone number. Check and try again.';
              break;
            case 'too-many-requests':
              errorMsg = 'Too many requests. Try again later.';
              break;
            case 'operation-not-allowed':
              errorMsg = 'Phone authentication is not enabled in Firebase.';
              break;
            case 'network-request-failed':
              errorMsg = 'Network error. Check your internet connection.';
              break;
            case 'quota-exceeded':
              errorMsg = 'SMS quota exceeded. Try again later.';
              break;
            default:
              errorMsg = 'Error: ${e.message ?? 'Unknown error'}';
          }
          
          onError(errorMsg);
        },
        
        // ── Code auto-retrieval timeout ────────────────────────────────
        codeAutoRetrievalTimeout: (String verificationId) {
          debugPrint('⏱️  Auto-retrieval timeout. Use manual code entry.');
        },
      );
    } catch (e) {
      debugPrint('❌ sendPhoneOtp error: $e');
      onError('Could not send OTP. Please check your internet and try again.');
    }
  }

  // ══════════════════════════════════════════════════════════════════════
  // VERIFY OTP & LOGIN
  // ══════════════════════════════════════════════════════════════════════
  
  /// Verify OTP and get user data.
  /// 
  /// Returns:
  /// {
  ///   'uid': 'firebase_uid',
  ///   'displayName': 'User Name',
  ///   'phoneNumber': '+919876543210',
  ///   'isNewUser': true/false,
  ///   'token': 'jwt_token'  // Backend token
  /// }
  Future<Map<String, dynamic>?> verifyOtpAndLogin({
    required String verificationId,
    required String otp,
    required String phoneNumber,
  }) async {
    try {
      if (otp.isEmpty || otp.length != 6) {
        throw FirebaseAuthException(
          code: 'invalid-otp',
          message: 'OTP must be 6 digits',
        );
      }

      debugPrint('🔐 Verifying OTP for: $phoneNumber');

      // ── Test mode ──────────────────────────────────────────────────
      if (ServerConfig.testMode) {
        if (verificationId.startsWith('test_') && otp == ServerConfig.testOtp) {
          debugPrint('✅ Test OTP verified');
          return {
            'uid': 'test_user_${DateTime.now().millisecondsSinceEpoch}',
            'displayName': 'Test User',
            'phoneNumber': phoneNumber,
            'isNewUser': true,
            'token': 'test_token_${DateTime.now().millisecondsSinceEpoch}',
          };
        } else {
          throw FirebaseAuthException(
            code: 'invalid-verification-code',
            message: 'Wrong OTP. Use "${ServerConfig.testOtp}" in test mode.',
          );
        }
      }

      // ── Real Firebase verification ────────────────────────────────
      final credential = PhoneAuthProvider.credential(
        verificationId: verificationId,
        smsCode: otp,
      );

      final userCredential = await _auth.signInWithCredential(credential);
      final user = userCredential.user;

      if (user == null) {
        throw FirebaseAuthException(
          code: 'user-not-found',
          message: 'User creation failed',
        );
      }

      debugPrint('✅ OTP verified. Firebase UID: ${user.uid}');

      // ── Exchange Firebase credentials for JWT ──────────────────────
      final userData = await _loginWithBackend(
        phone: phoneNumber,
        name: user.displayName ?? 'User',
        firebaseUid: user.uid,
      );

      if (userData == null) {
        throw Exception('Backend authentication failed');
      }

      return {
        'uid': user.uid,
        'displayName': user.displayName ?? 'User',
        'phoneNumber': user.phoneNumber ?? phoneNumber,
        'isNewUser': userCredential.additionalUserInfo?.isNewUser ?? false,
        'token': userData['token'],
        ...userData,
      };
    } on FirebaseAuthException catch (e) {
      debugPrint('❌ OTP verification failed: ${e.code} - ${e.message}');
      
      String errorMsg;
      switch (e.code) {
        case 'invalid-verification-code':
          errorMsg = 'Invalid OTP. Check and try again.';
          break;
        case 'session-expired':
          errorMsg = 'OTP expired. Request a new one.';
          break;
        case 'too-many-requests':
          errorMsg = 'Too many failed attempts. Try again later.';
          break;
        case 'credential-already-in-use':
          errorMsg = 'This phone is already registered.';
          break;
        case 'invalid-otp':
        case 'invalid-phone-number':
          errorMsg = e.message ?? 'Invalid phone or OTP';
          break;
        default:
          errorMsg = e.message ?? 'Verification failed';
      }
      
      throw FirebaseAuthException(code: e.code, message: errorMsg);
    } catch (e) {
      debugPrint('❌ verifyOtpAndLogin error: $e');
      throw Exception('Verification failed: $e');
    }
  }

  // ══════════════════════════════════════════════════════════════════════
  // BACKEND LOGIN (Exchange Firebase for JWT)
  // ══════════════════════════════════════════════════════════════════════
  
  /// Call backend to exchange Firebase credentials for JWT token.
  Future<Map<String, dynamic>?> _loginWithBackend({
    required String phone,
    required String name,
    required String firebaseUid,
  }) async {
    final baseUrl = ServerConfig.serverUrl;
    final timeout = Duration(seconds: ServerConfig.timeoutSeconds);
    final phoneDigits = phone.replaceAll(RegExp(r'[^\d]'), '');

    debugPrint('🔐 Exchanging Firebase credentials for JWT at: $baseUrl');

    try {
      // ── Try phone-login endpoint ──────────────────────────────────
      final response = await http.post(
        Uri.parse('$baseUrl/api/auth/phone-login'),
        headers: {
          'Content-Type': 'application/json',
          'ngrok-skip-browser-warning': 'true',
        },
        body: jsonEncode({
          'phone': phone,
          'name': name,
          'firebaseUid': firebaseUid,
        }),
      ).timeout(timeout);

      debugPrint('📡 phone-login response: ${response.statusCode}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        
        if (data['success'] == true && data['token'] != null) {
          final token = data['token'] as String;
          await ApiService.saveToken(token);
          
          // Save user info locally
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('nviq_user_phone', phone);
          
          debugPrint('✅ Backend login successful. Token saved.');
          return {
            'token': token,
            'user': data['user'] ?? {'phone': phone, 'name': name},
            ...data,
          };
        }
      }

      // ── Fallback: Register then login ──────────────────────────────
      debugPrint('⚠️  phone-login failed. Attempting fallback registration...');
      return await _registerAndLogin(
        phone: phone,
        name: name,
        firebaseUid: firebaseUid,
        email: '$phoneDigits@nviq.app',
        password: 'nviq_$phoneDigits',
        timeout: timeout,
      );
    } catch (e) {
      debugPrint('❌ Backend login error: $e');
      throw Exception('Server connection failed. Check your network and try again.');
    }
  }

  /// Fallback registration and login.
  Future<Map<String, dynamic>?> _registerAndLogin({
    required String phone,
    required String name,
    required String firebaseUid,
    required String email,
    required String password,
    required Duration timeout,
  }) async {
    final baseUrl = ServerConfig.serverUrl;

    try {
      // 1. Try to register
      debugPrint('📝 Attempting registration...');
      var response = await http.post(
        Uri.parse('$baseUrl/api/auth/register'),
        headers: {
          'Content-Type': 'application/json',
          'ngrok-skip-browser-warning': 'true',
        },
        body: jsonEncode({
          'name': name,
          'email': email,
          'password': password,
          'phone': phone,
        }),
      ).timeout(timeout);

      debugPrint('📡 register response: ${response.statusCode}');

      // 2. If user exists (409), login instead
      if (response.statusCode == 409 || response.statusCode == 400) {
        debugPrint('👤 User already exists. Logging in instead...');
        response = await http.post(
          Uri.parse('$baseUrl/api/auth/login'),
          headers: {
            'Content-Type': 'application/json',
            'ngrok-skip-browser-warning': 'true',
          },
          body: jsonEncode({
            'email': email,
            'password': password,
          }),
        ).timeout(timeout);

        debugPrint('📡 login response: ${response.statusCode}');
      }

      // 3. Parse response
      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        
        if (data['success'] == true && data['token'] != null) {
          final token = data['token'] as String;
          await ApiService.saveToken(token);
          
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('nviq_user_phone', phone);
          
          debugPrint('✅ Fallback registration/login successful.');
          return {
            'token': token,
            'user': data['user'] ?? {'phone': phone, 'name': name},
            ...data,
          };
        }
      }

      throw Exception('Registration failed: ${response.statusCode}');
    } catch (e) {
      debugPrint('❌ Fallback auth error: $e');
      rethrow;
    }
  }

  // ══════════════════════════════════════════════════════════════════════
  // SIGN OUT
  // ══════════════════════════════════════════════════════════════════════
  
  /// Sign out user from Firebase and clear local tokens.
  Future<void> signOut() async {
    try {
      await _auth.signOut();
      await ApiService.clearToken();
      
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('nviq_user_phone');
      
      debugPrint('✅ User signed out');
    } catch (e) {
      debugPrint('❌ Sign out error: $e');
      rethrow;
    }
  }

  // ══════════════════════════════════════════════════════════════════════
  // GETTERS
  // ══════════════════════════════════════════════════════════════════════
  
  User? get currentUser => _auth.currentUser;
  bool get isSignedIn => _auth.currentUser != null;

  /// Get Firebase ID token (for backend requests).
  Future<String?> getIdToken() async {
    try {
      return await _auth.currentUser?.getIdToken();
    } catch (e) {
      debugPrint('❌ getIdToken error: $e');
      return null;
    }
  }
}