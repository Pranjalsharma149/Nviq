// lib/main.dart
//
// ⚡ UPDATED: Firebase + NotificationService + Play Integrity Pre-warm
//             + Auth Failure Handler + Global Crash Protection
//
// 🆕 ADDITIONS for faster OTP (no existing logic removed):
//   1. Play Integrity activation → kills reCAPTCHA fallback (saves 5-8s)
//   2. Firebase Auth pre-warming → first OTP call has no cold-start cost
//
// 🔧 NEW ADDITIONS for crash protection and smooth re-auth:
//   3. ApiService.onAuthFailure callback registered → 401 = smooth re-login
//   4. FlutterError.onError → catches widget tree errors
//   5. runZonedGuarded → catches all uncaught async errors
//   6. ErrorWidget.builder → friendly screen instead of red-screen-of-death

import 'dart:async';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'providers/app_settings_provider.dart';
import 'providers/fleet_provider.dart';
import 'screens/splash_screen.dart';
import 'screens/login_screen.dart';
import 'screens/pin_screen.dart';
import 'screens/recovery_screen.dart';
import 'screens/home_shell.dart';
import 'screens/onboarding_screen.dart';
import 'services/api_service.dart';
import 'services/socket_service.dart';
import 'services/permissions_service.dart';
import 'services/notification_service.dart';
import 'firebase_options.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

// ═══════════════════════════════════════════════════════════════════════════
// ✨ BACKGROUND MESSAGE HANDLER (must be top-level function)
// ═══════════════════════════════════════════════════════════════════════════

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();

  debugPrint('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
  debugPrint('🔔 BACKGROUND MESSAGE HANDLER CALLED');
  debugPrint('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
  debugPrint('Title: ${message.notification?.title}');
  debugPrint('Body: ${message.notification?.body}');
  debugPrint('Data: ${message.data}');
  debugPrint('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━');

  if (message.notification != null) {
    await NotificationService.handleBackgroundMessage(message);
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// MAIN ENTRY POINT
// ═══════════════════════════════════════════════════════════════════════════

void main() {
  // 🔧 FIX: Catch Flutter framework / widget tree errors.
  // Without this, build errors silently crash the screen.
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('🔥 FlutterError: ${details.exception}');
    if (details.stack != null) debugPrint('Stack: ${details.stack}');
    // Later, if you add Crashlytics:
    // FirebaseCrashlytics.instance.recordFlutterError(details);
  };

  // 🔧 FIX: Replace the red error screen with a friendly message in release mode.
  // In debug mode we keep the red screen so developers see what broke.
  ErrorWidget.builder = (FlutterErrorDetails details) {
    debugPrint('🔥 Widget build error: ${details.exception}');
    if (kReleaseMode) {
      return Container(
        color: const Color(0xff04060f),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded,
                color: Color(0xffef4444), size: 48),
            const SizedBox(height: 16),
            Text(
              'Something went wrong.',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              'Please restart the app.',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                  color: Colors.white.withOpacity(0.6), fontSize: 13),
            ),
          ],
        ),
      );
    }
    return ErrorWidget(details.exception);
  };

  // 🔧 FIX: Wrap entire main body in runZonedGuarded so ANY uncaught async
  // exception is caught instead of crashing the app silently.
  runZonedGuarded<Future<void>>(() async {
    WidgetsFlutterBinding.ensureInitialized();

    final bootTimer = Stopwatch()..start();

    // ✅ Initialize Firebase (required first)
    debugPrint('🔥 Initializing Firebase...');
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    debugPrint('✅ Firebase initialized (${bootTimer.elapsedMilliseconds}ms)');

    // ═══════════════════════════════════════════════════════════════════
    // ⚡ PLAY INTEGRITY PRE-WARM (Biggest OTP speed boost!)
    // ═══════════════════════════════════════════════════════════════════
    unawaited(_activateAppCheck());

    // ═══════════════════════════════════════════════════════════════════
    // ⚡ FIREBASE AUTH PRE-WARM
    // ═══════════════════════════════════════════════════════════════════
    unawaited(_preWarmFirebaseAuth());

    // ✨ Register background message handler BEFORE NotificationService init
    debugPrint('📱 Registering background message handler...');
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
    debugPrint('✅ Background handler registered');

    // ✨ Initialize NotificationService
    debugPrint('🔔 Initializing NotificationService...');
    await NotificationService.init();
    debugPrint('✅ NotificationService initialized');

    // ✅ Lock orientation
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);

    // ✅ System UI styling
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Color(0xff08080c),
      systemNavigationBarIconBrightness: Brightness.light,
    ));

    // ✅ Initialize services
    debugPrint('⚙️ Initializing other services...');
    ApiService().initialize();
    SocketService().initialize();
    await PermissionsService().initializePermissions();
    debugPrint('✅ Services initialized');

    // ═══════════════════════════════════════════════════════════════════
    // 🔧 NEW: Register the auth failure callback.
    //
    // When any API call returns 401 (token expired/invalid), this fires.
    // We wipe ONLY the token (not phone or pin_setup) and route back to
    // /login. The login screen will pre-fill the phone number and the user
    // re-verifies OTP → fresh token → back to PIN → smoothly continue.
    //
    // Without this, expired tokens caused silent failures (empty dashboard,
    // no error shown) → user confused → force-close → "auto-logout."
    // ═══════════════════════════════════════════════════════════════════
    ApiService.onAuthFailure = () {
      debugPrint('🔒 Auth failure → routing to /login');
      navigatorKey.currentState?.pushNamedAndRemoveUntil(
        '/login',
        (route) => false,
      );
    };

    // ✅ Load settings before runApp so theme is ready on first frame
    final settings = AppSettingsProvider();
    await settings.load();

    bootTimer.stop();
    debugPrint('🚀 App boot complete in ${bootTimer.elapsedMilliseconds}ms');
    runApp(NviqApp(settings: settings));
  }, (error, stack) {
    // 🔧 Catches anything that escaped every other handler.
    debugPrint('🔥 Uncaught async error: $error');
    debugPrint('Stack: $stack');
    // Later, if you add Crashlytics:
    // FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
  });
}

// ═══════════════════════════════════════════════════════════════════════════
// 🆕 PLAY INTEGRITY ACTIVATION (fire-and-forget)
// ═══════════════════════════════════════════════════════════════════════════

Future<void> _activateAppCheck() async {
  try {
    final sw = Stopwatch()..start();
    await FirebaseAppCheck.instance.activate(
      androidProvider: AndroidProvider.playIntegrity,
      appleProvider: AppleProvider.appAttest,
    );
    sw.stop();
    debugPrint('🛡️ Play Integrity activated in ${sw.elapsedMilliseconds}ms');
  } catch (e) {
    // Non-fatal: if App Check fails, Firebase Phone Auth still works
    // (will just fall back to reCAPTCHA — slower but functional).
    debugPrint('⚠️ App Check activation failed (non-fatal): $e');
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// 🆕 FIREBASE AUTH PRE-WARM (fire-and-forget)
// ═══════════════════════════════════════════════════════════════════════════

Future<void> _preWarmFirebaseAuth() async {
  try {
    // Set language code (otherwise Firebase auto-detects on first call — slow)
    await FirebaseAuth.instance.setLanguageCode('en');

    // Touch authStateChanges to force native SDK initialization.
    // Times out at 100ms — we don't actually care about the result,
    // we just want the SDK warmed up.
    await FirebaseAuth.instance
        .authStateChanges()
        .first
        .timeout(const Duration(milliseconds: 100), onTimeout: () => null);

    debugPrint('🔐 Firebase Auth pre-warmed');
  } catch (_) {
    // Safe to ignore — pre-warming is best-effort
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// MAIN APP WIDGET
// ═══════════════════════════════════════════════════════════════════════════

class NviqApp extends StatelessWidget {
  final AppSettingsProvider settings;
  const NviqApp({super.key, required this.settings});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AppSettingsProvider>.value(value: settings),
        ChangeNotifierProvider(create: (_) => FleetProvider()),
      ],
      child: Consumer<AppSettingsProvider>(
        builder: (context, s, _) {
          return AppThemeWrapper(
            child: MaterialApp(
              title: 'NVIQ Fleet',
              navigatorKey: navigatorKey,
              debugShowCheckedModeBanner: false,
              theme: _buildTheme(isDark: s.darkMode),
              initialRoute: '/splash',
              routes: {
                '/splash':     (_) => const SplashScreen(),
                '/login':      (_) => const LoginScreen(),
                '/pin':        (_) => const PinScreen(mode: PinMode.verify, phone: ''),
                '/recovery':   (_) => const RecoveryScreen(),
                '/onboarding': (_) => const OnboardingScreen(),
                '/home':       (_) => const HomeShell(),
              },
              // ✅ KEY FIX: Re-expose providers below the Navigator
              builder: (context, child) {
                return MultiProvider(
                  providers: [
                    ChangeNotifierProvider<AppSettingsProvider>.value(
                        value: s),
                    ChangeNotifierProvider<FleetProvider>.value(
                        value: Provider.of<FleetProvider>(context,
                            listen: false)),
                  ],
                  child: AppThemeWrapper(
                    child: child ?? const SizedBox(),
                  ),
                );
              },
              // ✨ Handle unknown routes gracefully
              onUnknownRoute: (RouteSettings settings) {
                return MaterialPageRoute(
                  builder: (context) => Scaffold(
                    backgroundColor: const Color(0xff08080c),
                    body: Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 64,
                            color: Colors.orange,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Route Not Found',
                            style: GoogleFonts.poppins(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Route: ${settings.name}',
                            style: GoogleFonts.poppins(
                              fontSize: 14,
                              color: Colors.grey,
                            ),
                          ),
                          const SizedBox(height: 24),
                          ElevatedButton(
                            onPressed: () =>
                                Navigator.pushNamedAndRemoveUntil(
                              context,
                              '/home',
                              (route) => false,
                            ),
                            child: const Text('Go Home'),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────
  // BUILD THEME
  // ───────────────────────────────────────────────────────────────────────

  ThemeData _buildTheme({required bool isDark}) {
    final base = isDark ? ThemeData.dark() : ThemeData.light();
    return ThemeData(
      brightness: isDark ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor:
          isDark ? const Color(0xff08080c) : const Color(0xfff0f2f8),
      colorScheme: isDark
          ? const ColorScheme.dark(
              primary: Color(0xff3b82f6),
              secondary: Color(0xff10b981),
              surface: Color(0xff12121e),
              error: Color(0xffef4444),
            )
          : const ColorScheme.light(
              primary: Color(0xff2563eb),
              secondary: Color(0xff10b981),
              surface: Color(0xffffffff),
              error: Color(0xffef4444),
            ),
      textTheme: GoogleFonts.poppinsTextTheme(base.textTheme).apply(
        bodyColor:    isDark ? Colors.white : const Color(0xff0f172a),
        displayColor: isDark ? Colors.white : const Color(0xff0f172a),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor:
            isDark ? const Color(0xff12121e) : const Color(0xffffffff),
        foregroundColor: isDark ? Colors.white : const Color(0xff0f172a),
        elevation: 0,
        centerTitle: true,
      ),
      useMaterial3: true,
    );
  }
}