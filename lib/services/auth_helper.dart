// lib/services/auth_helper.dart
//
// Unified Authentication & Session Helper
// Wipes all user data (tokens, PIN setup flags, cached vehicles) on logout
// to ensure a clean state for the next session.

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';

import '../providers/fleet_provider.dart';
import '../main.dart' show navigatorKey;
import 'api_service.dart';
import 'socket_service.dart';

class AuthHelper {
  /// Clears all local user credentials, preferences, vehicle caches,
  /// and redirects the user to the Login screen.
  static Future<void> logout(BuildContext context) async {
    try {
      // Capture FleetProvider before any async gaps.
      final fleet = Provider.of<FleetProvider>(context, listen: false);

      // 1. Reset FleetProvider in-memory state
      fleet.reset();

      // 2. Disconnect socket
      SocketService().disconnect();

      final prefs = await SharedPreferences.getInstance();

      // 3. Clear user-scoped vehicle cache
      final nviqId = prefs.getString('nviq_user_id') ?? '';
      if (nviqId.isNotEmpty) {
        try {
          await fleet.clearUserVehicles(nviqId);
        } catch (e) {
          debugPrint('⚠️ AuthHelper: vehicle cache clear failed: $e');
        }
      }

      // 4. Clear API token
      await ApiService.clearToken();

      // 5. Clear vehicle-scoped SharedPreferences keys
      for (final key in prefs.getKeys().toList()) {
        if (key.startsWith('nviq_trips_v1_') ||
            key.startsWith('nviq_alert_cfg_v1_') ||
            key.startsWith('nviq_vehicles_')) {
          await prefs.remove(key);
        }
      }

      // 6. Clear all user-specific credentials and flags
      for (final key in const [
        'auth_token',
        'pin_setup_complete',
        'user_registered',
        'user_phone',
        'first_login_timestamp',
        'firebase_uid',
        'user_name',
        'token_expiry',
        'nviq_user_id',
        'nviq_user_profile_v2',
        'nviq_profile_photo_filename',
        'nviq_referral_code',
        'nviq_user_phone',
        'user_pin_hash',
        'pin_enabled',
        'pin_phone',
        'fleet_persistent_state',
        'nviq_token',
        'geofences_v1',
        'commands_v1',
        'onboarding_complete',
      ]) {
        await prefs.remove(key);
      }

      debugPrint('✅ AuthHelper.logout: session cleared');

      // 7. Navigate to login — use the global navigatorKey so this always
      //    fires even if the calling widget's context is no longer mounted.
      navigatorKey.currentState
          ?.pushNamedAndRemoveUntil('/login', (route) => false);
    } catch (e) {
      debugPrint('❌ AuthHelper.logout: $e');
      // Best-effort redirect even on error
      navigatorKey.currentState
          ?.pushNamedAndRemoveUntil('/login', (route) => false);
    }
  }
}
