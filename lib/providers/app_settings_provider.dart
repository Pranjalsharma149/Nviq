// lib/providers/app_settings_provider.dart
//
// ── NVIQ App Settings Provider ──────────────────────────────────────────────
// Single source of truth for all live settings.
// Every screen reads theme colors from AppColors.of(context).
// Changes here automatically rebuild ALL listening screens.
//
// HOW TO USE IN ANY SCREEN:
//   1. Read theme colors:
//        final c = AppColors.of(context);
//        Scaffold(backgroundColor: c.bg, ...)
//
//   2. Read a setting:
//        final s = context.watch<AppSettingsProvider>();
//        if (s.soundAlerts) { playSound(); }
//
//   3. Change a setting (from settings screen):
//        context.read<AppSettingsProvider>().setDarkMode(false);

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ─────────────────────────────────────────────────────────────────────────────
// KEYS
// ─────────────────────────────────────────────────────────────────────────────
class _K {
  static const darkMode    = 'pref_dark_mode';
  static const pushNotif   = 'pref_push_notif';
  static const soundAlerts = 'pref_sound_alerts';
  static const vibration   = 'pref_vibration';
  static const mapType     = 'pref_map_type'; // 'normal' | 'satellite' | 'hybrid'
}

// ─────────────────────────────────────────────────────────────────────────────
// PROVIDER
// ─────────────────────────────────────────────────────────────────────────────
class AppSettingsProvider extends ChangeNotifier {
  // ── Defaults ───────────────────────────────────────────────────────────────
  bool   _darkMode    = true;
  bool   _pushNotif   = true;
  bool   _soundAlerts = true;
  bool   _vibration   = true;
  String _mapType     = 'normal';
  bool   _loaded      = false;

  // ── Getters ────────────────────────────────────────────────────────────────
  bool   get darkMode    => _darkMode;
  bool   get pushNotif   => _pushNotif;
  bool   get soundAlerts => _soundAlerts;
  bool   get vibration   => _vibration;
  String get mapType     => _mapType;
  bool   get loaded      => _loaded;

  // ── Colour palette based on dark/light mode ────────────────────────────────
  AppColorScheme get colors => _darkMode
      ? const AppColorScheme.dark()
      : const AppColorScheme.light();

  // ── Load from SharedPreferences (call once at app start) ──────────────────
  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    _darkMode    = p.getBool(_K.darkMode)    ?? true;
    _pushNotif   = p.getBool(_K.pushNotif)   ?? true;
    _soundAlerts = p.getBool(_K.soundAlerts) ?? true;
    _vibration   = p.getBool(_K.vibration)   ?? true;
    _mapType     = p.getString(_K.mapType)   ?? 'normal';
    _loaded      = true;
    notifyListeners();
  }

  // ── Setters (save + notify) ────────────────────────────────────────────────
  Future<void> setDarkMode(bool v) async {
    _darkMode = v;
    await _save(_K.darkMode, v);
    // Update system UI overlay to match
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: v ? Brightness.light : Brightness.dark,
    ));
    notifyListeners();
  }

  Future<void> setPushNotif(bool v) async {
    _pushNotif = v;
    await _save(_K.pushNotif, v);
    notifyListeners();
  }

  Future<void> setSoundAlerts(bool v) async {
    _soundAlerts = v;
    await _save(_K.soundAlerts, v);
    notifyListeners();
  }

  Future<void> setVibration(bool v) async {
    _vibration = v;
    await _save(_K.vibration, v);
    // Give immediate haptic feedback when turning ON
    if (v) HapticFeedback.mediumImpact();
    notifyListeners();
  }

  Future<void> setMapType(String v) async {
    _mapType = v;
    final p = await SharedPreferences.getInstance();
    await p.setString(_K.mapType, v);
    notifyListeners();
  }

  Future<void> _save(String key, bool value) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(key, value);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// APP COLOUR SCHEME
// All screens read colours from here — never hardcode colours in screens.
//
// Usage:
//   final c = AppColors.of(context);   // reads from nearest Provider
//   Container(color: c.bg)
// ─────────────────────────────────────────────────────────────────────────────
class AppColorScheme {
  final Color bg;          // main scaffold background
  final Color card;        // card / tile background
  final Color cardMid;     // slightly lighter card
  final Color border;      // subtle border colour
  final Color textPrimary; // main text
  final Color textSub;     // subtitle / hint text
  final Color textMuted;   // very dim text
  final Color accent;      // blue accent (unchanged in both modes)
  final Color accentGlow;  // glow version of accent
  final bool  isDark;

  const AppColorScheme._({
    required this.bg,
    required this.card,
    required this.cardMid,
    required this.border,
    required this.textPrimary,
    required this.textSub,
    required this.textMuted,
    required this.accent,
    required this.accentGlow,
    required this.isDark,
  });

  const AppColorScheme.dark() : this._(
    bg:          const Color(0xff08080c),
    card:        const Color(0xff12121e),
    cardMid:     const Color(0xff1a1a2e),
    border:      const Color(0x14ffffff),
    textPrimary: Colors.white,
    textSub:     const Color(0x99ffffff),
    textMuted:   const Color(0x3dffffff),
    accent:      const Color(0xff3b82f6),
    accentGlow:  const Color(0x333b82f6),
    isDark:      true,
  );

  const AppColorScheme.light() : this._(
    bg:          const Color(0xfff0f2f8),
    card:        const Color(0xffffffff),
    cardMid:     const Color(0xfff7f8fc),
    border:      const Color(0x1a000000),
    textPrimary: const Color(0xff0f172a),
    textSub:     const Color(0xff475569),
    textMuted:   const Color(0xff94a3b8),
    accent:      const Color(0xff2563eb),
    accentGlow:  const Color(0x1a2563eb),
    isDark:      false,
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// CONVENIENCE EXTENSION
// Lets any widget call:  AppColors.of(context).bg
// ─────────────────────────────────────────────────────────────────────────────
class AppColors {
  static AppColorScheme of(BuildContext context) {
    // Uses listen: true so the widget rebuilds on theme change
    final provider = context
        .dependOnInheritedWidgetOfExactType<_AppColorsInherited>();
    return provider?.colors ?? const AppColorScheme.dark();
  }
}

// Internal inherited widget — set up in main.dart wrapper below
class _AppColorsInherited extends InheritedWidget {
  final AppColorScheme colors;
  const _AppColorsInherited({
    required this.colors,
    required super.child,
  });

  @override
  bool updateShouldNotify(_AppColorsInherited old) =>
      old.colors.isDark != colors.isDark;
}

// ─────────────────────────────────────────────────────────────────────────────
// APP THEME WRAPPER  ← wrap your MaterialApp with this
//
// In main.dart:
//
//   void main() async {
//     WidgetsFlutterBinding.ensureInitialized();
//     final settings = AppSettingsProvider();
//     await settings.load();
//     runApp(
//       ChangeNotifierProvider.value(
//         value: settings,
//         child: const NviqApp(),
//       ),
//     );
//   }
//
//   class NviqApp extends StatelessWidget {
//     const NviqApp({super.key});
//     @override
//     Widget build(BuildContext context) {
//       final settings = context.watch<AppSettingsProvider>();
//       return AppThemeWrapper(
//         child: MaterialApp(
//           theme: settings.darkMode ? ThemeData.dark() : ThemeData.light(),
//           ...
//         ),
//       );
//     }
//   }
// ─────────────────────────────────────────────────────────────────────────────
class AppThemeWrapper extends StatelessWidget {
  final Widget child;
  const AppThemeWrapper({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettingsProvider>();
    return _AppColorsInherited(
      colors: settings.colors,
      child: child,
    );
  }
}