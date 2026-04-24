// lib/config/auth_config.dart
import 'package:flutter/foundation.dart';

@immutable
class AuthConfig {
  static const bool enableTestMode = bool.fromEnvironment(
    'AUTH_ENABLE_TEST_MODE',
    defaultValue: true,
  );
  static const String testOtpCode = '123456';
  static const bool enableDebugLogging = bool.fromEnvironment(
    'AUTH_ENABLE_DEBUG_LOGS',
    defaultValue: false,
  );

  const AuthConfig();
  factory AuthConfig.defaultConfig() => const AuthConfig();
}