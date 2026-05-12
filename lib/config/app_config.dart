// lib/config/app_config.dart
import 'package:flutter/foundation.dart';

@immutable
class AppConfig {
  static const bool enableDebugLogging = bool.fromEnvironment(
    'APP_ENABLE_DEBUG_LOGS',
    defaultValue: false,
  );
  static const bool enableCrashReporting = bool.fromEnvironment(
    'APP_ENABLE_CRASH_REPORTING',
    defaultValue: true,
  );
  static const String appVersion = '2.1.7';
  const AppConfig();

  static num? get wanwayLatOffset => null;
}