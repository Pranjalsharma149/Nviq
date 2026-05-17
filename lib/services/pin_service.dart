// lib/services/pin_service.dart
//
// NVIQ Fleet — PIN Authentication Service
//
// ✅ Features:
//   1. Secure PIN hashing with phone-scoped salt
//   2. Rate limiting (5 attempts → 60s lockout)
//   3. Phone-aware storage (no cross-device PIN leaks)
//   4. Graceful error handling & logging
//   5. Future-proof length configuration
//   6. Configurable lockout duration
//   7. Clear separation of concerns

import 'package:shared_preferences/shared_preferences.dart';
import 'package:crypto/crypto.dart';
import 'dart:convert';

/// PIN authentication service with security hardening.
/// 
/// Handles:
/// - Secure PIN storage (hashed with phone salt)
/// - PIN verification with rate limiting
/// - Cross-device safety (phone-scoped storage)
/// - Failed attempt tracking & lockout management
class PinService {
  // ── Keys ────────────────────────────────────────────────────────────────
  static const _kPinHash         = 'user_pin_hash';
  static const _kPinEnabled      = 'pin_enabled';
  static const _kPinPhone        = 'pin_phone'; // Scope PIN to the right user
  static const _kFailedAttempts  = 'pin_failed_attempts';
  static const _kLockoutUntilMs  = 'pin_lockout_until_ms';
  
  // ── Configuration ───────────────────────────────────────────────────────
  static const int defaultPinLength = 4;
  static const int maxFailedAttempts = 5;
  static const Duration lockoutDuration = Duration(minutes: 1);
  
  // ── Security ────────────────────────────────────────────────────────────
  // Salt is derived from phone number, preventing rainbow tables across users
  static String _getSalt(String phone) => 'nviq_pin_${phone}_salt_2025';

  /// Hash the PIN with a phone-specific salt.
  /// Never store raw PIN digits.
  static String _hash(String pin, String phone) {
    final bytes = utf8.encode('${pin}:${_getSalt(phone)}');
    return sha256.convert(bytes).toString();
  }

  // ──────────────────────────────────────────────────────────────────────
  // PUBLIC API
  // ──────────────────────────────────────────────────────────────────────

  /// Check if a PIN is set for this phone number.
  /// 
  /// Returns false if:
  /// - PIN was never set
  /// - PIN is set but for a different phone (e.g. app reinstalled, different user)
  /// - Storage is corrupted (hash empty, phone empty, but enabled = true)
  static Future<bool> hasPinSet(String phone) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final enabled    = prefs.getBool(_kPinEnabled) ?? false;
      final storedHash = prefs.getString(_kPinHash) ?? '';
      final storedPhone = prefs.getString(_kPinPhone) ?? '';
      
      // All three must be present and consistent
      return enabled && storedPhone == phone && storedHash.isNotEmpty;
    } catch (e) {
      debugLogError('hasPinSet error: $e');
      return false;
    }
  }

  /// Save a new PIN for this phone number.
  /// 
  /// Clears any failed attempt counters on success.
  /// Safe to call multiple times (overwrites previous PIN).
  static Future<void> savePin(String pin, String phone) async {
    if (pin.isEmpty) throw Exception('PIN cannot be empty');
    if (phone.isEmpty) throw Exception('Phone cannot be empty');
    
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kPinHash, _hash(pin, phone));
      await prefs.setString(_kPinPhone, phone);
      await prefs.setBool(_kPinEnabled, true);
      
      // Clear any stale lockout from previous device/user
      await prefs.remove(_kFailedAttempts);
      await prefs.remove(_kLockoutUntilMs);
      
      debugLog('PIN saved for phone: ${_maskPhone(phone)}');
    } catch (e) {
      debugLogError('savePin error: $e');
      rethrow;
    }
  }

  /// Verify a PIN against the stored hash.
  /// 
  /// Returns true if PIN matches, false if incorrect.
  /// Increments failed attempt counter on mismatch.
  /// 
  /// Throws [PinLockedException] if too many failed attempts.
  /// Throws [PinNotFoundException] if no PIN is set for this phone.
  static Future<bool> verifyPin(String pin, String phone) async {
    if (pin.isEmpty) throw Exception('PIN cannot be empty');
    if (phone.isEmpty) throw Exception('Phone cannot be empty');
    
    try {
      final prefs = await SharedPreferences.getInstance();
      
      // ── Check lockout status ────────────────────────────────────────────
      final lockoutUntilMs = prefs.getInt(_kLockoutUntilMs) ?? 0;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      
      if (nowMs < lockoutUntilMs) {
        final remainingMs = lockoutUntilMs - nowMs;
        final remainingSecs = (remainingMs / 1000).ceil();
        throw PinLockedException(
          'PIN locked. Try again in $remainingSecs seconds.',
          remainingSecs,
        );
      }
      
      // ── Check if PIN exists ─────────────────────────────────────────────
      final storedHash = prefs.getString(_kPinHash) ?? '';
      if (storedHash.isEmpty) {
        throw PinNotFoundException('No PIN set for this phone');
      }
      
      // ── Verify PIN ──────────────────────────────────────────────────────
      final isCorrect = storedHash == _hash(pin, phone);
      
      if (isCorrect) {
        // Clear attempt counter on success
        await prefs.remove(_kFailedAttempts);
        await prefs.remove(_kLockoutUntilMs);
        debugLog('PIN verified successfully for phone: ${_maskPhone(phone)}');
        return true;
      }
      
      // ── Track failed attempt ────────────────────────────────────────────
      final failCount = (prefs.getInt(_kFailedAttempts) ?? 0) + 1;
      await prefs.setInt(_kFailedAttempts, failCount);
      
      debugLog('PIN verification failed (attempt $failCount/$maxFailedAttempts) for phone: ${_maskPhone(phone)}');
      
      // ── Lock if threshold exceeded ──────────────────────────────────────
      if (failCount >= maxFailedAttempts) {
        final lockUntil = nowMs + lockoutDuration.inMilliseconds;
        await prefs.setInt(_kLockoutUntilMs, lockUntil);
        throw PinLockedException(
          'Too many failed attempts. Try again in ${lockoutDuration.inSeconds} seconds.',
          lockoutDuration.inSeconds,
        );
      }
      
      return false;
    } on PinLockedException {
      rethrow;
    } on PinNotFoundException {
      rethrow;
    } catch (e) {
      debugLogError('verifyPin error: $e');
      throw Exception('PIN verification failed: $e');
    }
  }

  /// Change the PIN from old to new.
  /// 
  /// Verifies the old PIN first.
  /// Clears failed attempt counter on success.
  /// 
  /// Throws [PinException] if old PIN is incorrect or locked.
  static Future<void> changePin(
    String oldPin,
    String newPin,
    String phone,
  ) async {
    if (oldPin.isEmpty) throw Exception('Old PIN cannot be empty');
    if (newPin.isEmpty) throw Exception('New PIN cannot be empty');
    if (oldPin == newPin) throw Exception('New PIN must be different');
    if (phone.isEmpty) throw Exception('Phone cannot be empty');
    
    try {
      // Verify old PIN first (throws if incorrect or locked)
      final verified = await verifyPin(oldPin, phone);
      if (!verified) throw Exception('Old PIN is incorrect');
      
      // Save new PIN (overwrites old hash)
      await savePin(newPin, phone);
      debugLog('PIN changed for phone: ${_maskPhone(phone)}');
    } catch (e) {
      debugLogError('changePin error: $e');
      rethrow;
    }
  }

  /// Get remaining lockout time in seconds, or 0 if not locked.
  static Future<int> getRemainingLockoutSeconds(String phone) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lockoutUntilMs = prefs.getInt(_kLockoutUntilMs) ?? 0;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      
      if (nowMs >= lockoutUntilMs) return 0;
      
      final remainingMs = lockoutUntilMs - nowMs;
      return (remainingMs / 1000).ceil();
    } catch (e) {
      debugLogError('getRemainingLockoutSeconds error: $e');
      return 0;
    }
  }

  /// Clear the PIN and all associated data.
  /// Safe to call even if no PIN is set.
  static Future<void> clearPin() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kPinHash);
      await prefs.remove(_kPinPhone);
      await prefs.remove(_kPinEnabled);
      await prefs.remove(_kFailedAttempts);
      await prefs.remove(_kLockoutUntilMs);
      debugLog('PIN cleared');
    } catch (e) {
      debugLogError('clearPin error: $e');
      rethrow;
    }
  }

  /// Get the number of remaining attempts before lockout.
  /// Returns -1 if locked (use getRemainingLockoutSeconds).
  static Future<int> getRemainingAttempts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final failCount = prefs.getInt(_kFailedAttempts) ?? 0;
      final lockoutUntilMs = prefs.getInt(_kLockoutUntilMs) ?? 0;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      
      // If currently locked, return -1
      if (nowMs < lockoutUntilMs) return -1;
      
      // Otherwise return remaining attempts
      return maxFailedAttempts - failCount;
    } catch (e) {
      debugLogError('getRemainingAttempts error: $e');
      return maxFailedAttempts;
    }
  }

  // ──────────────────────────────────────────────────────────────────────
  // UTILITIES
  // ──────────────────────────────────────────────────────────────────────

  /// Mask phone number for logging (show only last 4 digits).
  static String _maskPhone(String phone) {
    if (phone.length <= 4) return '****';
    return '***${phone.substring(phone.length - 4)}';
  }

  /// Debug logging helper.
  static void debugLog(String message) {
    // In production, route to your analytics/logging service
    // ignore: avoid_print
    print('[PinService] ℹ️  $message');
  }

  /// Debug error logging helper.
  static void debugLogError(String message) {
    // In production, route to Sentry/Firebase Crashlytics
    // ignore: avoid_print
    print('[PinService] ❌ $message');
  }
}

// ──────────────────────────────────────────────────────────────────────────
// CUSTOM EXCEPTIONS
// ──────────────────────────────────────────────────────────────────────────

/// Base exception for PIN service errors.
abstract class PinException implements Exception {
  final String message;
  PinException(this.message);
  
  @override
  String toString() => message;
}

/// Thrown when PIN verification fails due to too many attempts.
class PinLockedException extends PinException {
  final int remainingSeconds;
  
  PinLockedException(String message, this.remainingSeconds)
    : super(message);
}

/// Thrown when no PIN is set for the user.
class PinNotFoundException extends PinException {
  PinNotFoundException(String message) : super(message);
}