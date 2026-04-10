// lib/main.dart
//
// NVIQ Fleet — App Entry Point
// Wires FleetProvider + SocketService + NavigatorKey

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';

import 'providers/fleet_provider.dart';
import 'services/api_service.dart';
import 'screens/dashboard_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Lock to portrait (optional — remove for landscape support)
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  // Dark status bar style
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor:          Colors.transparent,
    statusBarIconBrightness: Brightness.light,
  ));

  runApp(const NviqApp());
}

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
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness:      Brightness.dark,
          scaffoldBackgroundColor: const Color(0xff08080c),
          colorScheme: ColorScheme.dark(
            primary:   const Color(0xff3b82f6),
            secondary: const Color(0xff10b981),
            surface:   const Color(0xff12121e),
          ),
          textTheme: GoogleFonts.poppinsTextTheme(
            ThemeData.dark().textTheme,
          ),
          useMaterial3: true,
        ),
        home: const _SplashGate(),
      ),
    );
  }
}

/// Quick health-check splash — shows loading, then goes to Dashboard.
/// Replace with a real login flow when needed.
class _SplashGate extends StatefulWidget {
  const _SplashGate();

  @override
  State<_SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<_SplashGate> {
  bool _checking = true;
  bool _serverOk  = false;

  @override
  void initState() {
    super.initState();
    _checkServer();
  }

  Future<void> _checkServer() async {
    final ok = await ApiService.checkHealth();
    if (!mounted) return;
    setState(() {
      _serverOk  = ok;
      _checking  = false;
    });

    // Proceed to dashboard regardless — app works offline with cached data
    await Future.delayed(Duration(milliseconds: ok ? 600 : 1200));
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const DashboardScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xff08080c),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Logo
            Container(
              width: 100, height: 100,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xff1e3a8a), Color(0xff3b82f6)],
                  begin: Alignment.topLeft,
                  end:   Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(28),
                boxShadow: [
                  BoxShadow(
                    color:      const Color(0xff3b82f6).withOpacity(0.3),
                    blurRadius: 30,
                    offset:     const Offset(0, 10),
                  ),
                ],
              ),
              child: const Icon(Icons.gps_fixed_rounded,
                  color: Colors.white, size: 52),
            ),
            const SizedBox(height: 28),
            Text('NVIQ',
                style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontSize: 36,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 4)),
            Text('Fleet Intelligence',
                style: GoogleFonts.poppins(
                    color: Colors.white38, fontSize: 14)),
            const SizedBox(height: 48),
            if (_checking) ...[
              const SizedBox(
                width: 24, height: 24,
                child: CircularProgressIndicator(
                    color: Color(0xff3b82f6), strokeWidth: 2),
              ),
              const SizedBox(height: 14),
              Text('Connecting to server…',
                  style: GoogleFonts.poppins(
                      color: Colors.white38, fontSize: 12)),
            ] else ...[
              Icon(
                _serverOk ? Icons.check_circle_rounded : Icons.wifi_off_rounded,
                color: _serverOk ? const Color(0xff10b981) : Colors.orange,
                size: 28,
              ),
              const SizedBox(height: 8),
              Text(
                _serverOk
                    ? 'Connected — Loading fleet…'
                    : 'Offline mode — Cached data only',
                style: GoogleFonts.poppins(
                    color: _serverOk ? const Color(0xff10b981) : Colors.orange,
                    fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }
}