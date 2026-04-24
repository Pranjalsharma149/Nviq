// lib/config/analytics_config.dart
import 'package:flutter/foundation.dart';

@immutable
class AnalyticsConfig {
  final bool enabled;
  final Duration updateThrottleDuration;

  const AnalyticsConfig({
    this.enabled = true,
    this.updateThrottleDuration = const Duration(seconds: 10),
  });

  factory AnalyticsConfig.defaultConfig() => const AnalyticsConfig();
}