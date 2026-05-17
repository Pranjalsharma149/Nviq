// lib/main.dart

import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_core/firebase_core.dart';

import 'providers/app_settings_provider.dart';
import 'providers/fleet_provider.dart';
import 'screens/splash_screen.dart';
import 'screens/login_screen.dart';
import 'screens/pin_screen.dart';        // ✨ ADD THIS
import 'screens/recovery_screen.dart';   // ✨ ADD THIS
import 'screens/home_shell.dart';
import 'services/api_service.dart';
import 'services/socket_service.dart';
import 'services/permissions_service.dart';
import 'firebase_options.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // ✅ Firebase Init
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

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
  ApiService().initialize();
  SocketService().initialize();
  await PermissionsService().initializePermissions();

  // ✅ Load settings before runApp so theme is ready on first frame
  final settings = AppSettingsProvider();
  await settings.load();

  runApp(NviqApp(settings: settings));
}

class NviqApp extends StatelessWidget {
  final AppSettingsProvider settings;
  const NviqApp({super.key, required this.settings});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        // ✅ AppSettingsProvider registered with pre-loaded instance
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
                '/splash':    (_) => const SplashScreen(),
                '/login':     (_) => const LoginScreen(),
                '/pin':       (_) => const PinScreen(mode: PinMode.verify, phone: ''),  // ✨ ADD THIS
                '/recovery':  (_) => const RecoveryScreen(),                            // ✨ ADD THIS
                '/home':      (_) => const HomeShell(),
              },
              // ✅ KEY FIX: Re-expose providers below the Navigator so that
              //    every routed screen can access AppSettingsProvider and
              //    AppColors.of(context) without getting null.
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
              // ✨ OPTIONAL: Handle unknown routes gracefully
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