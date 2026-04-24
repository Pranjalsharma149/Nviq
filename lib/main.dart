// lib/main.dart

import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_core/firebase_core.dart';

import 'providers/fleet_provider.dart';
import 'screens/splash_screen.dart';
import 'screens/login_screen.dart';
import 'screens/home_shell.dart';
import 'services/api_service.dart';
import 'services/socket_service.dart';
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

  runApp(const NviqApp());
}

// ─────────────────────────────────────────────────────────────

class NviqApp extends StatelessWidget {
  const NviqApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => FleetProvider()),
      ],
      child: MaterialApp(
        title: 'NVIQ Fleet',
        navigatorKey: navigatorKey,
        debugShowCheckedModeBanner: false,
        theme: _theme(),

        // ✅ ALWAYS START FROM LOGIN (NO BYPASS)
        initialRoute: '/login',

        routes: {
          '/login': (_) => const LoginScreen(),
          '/home': (_) => const HomeShell(),
        },

        builder: (_, child) => child ?? const SizedBox(),
      ),
    );
  }

  ThemeData _theme() => ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xff08080c),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xff3b82f6),
          secondary: Color(0xff10b981),
          surface: Color(0xff12121e),
          error: Color(0xffef4444),
        ),
        textTheme: GoogleFonts.poppinsTextTheme(
          ThemeData.dark().textTheme,
        ).apply(
          bodyColor: Colors.white,
          displayColor: Colors.white,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xff12121e),
          foregroundColor: Colors.white,
          elevation: 0,
          centerTitle: true,
        ),
        useMaterial3: true,
      );
}