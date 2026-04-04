import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

// Import your new service
import 'services/socket_service.dart'; 
import 'providers/fleet_provider.dart';
import 'screens/splash_screen.dart';
import 'screens/login_screen.dart';
import 'screens/home_shell.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    // 1. Firebase initialization
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: "AIzaSyBqQl-RzXVRIIEAjEDm19Oa_6L6BaCX4mg",
          appId: "1:984834547745:android:686518ee7df78973b7c360",
          messagingSenderId: "984834547745",
          projectId: "nviq-fdc18",
          storageBucket: "nviq-fdc18.appspot.com",
        ),
      );
    }
    debugPrint("✅ Firebase Initialized Successfully");

    // 2. Initialize Socket Connection
    // This starts listening for those truck movements immediately
    SocketService().connectToServer();

  } catch (e) {
    debugPrint("❌ Init Error: $e");
  }

  runApp(const NVIQApp());
}

class NVIQApp extends StatelessWidget {
  const NVIQApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => FleetProvider()),
        // If you want to access socket data globally, you can add it here
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'NVIQ Fleet Tracking',
        
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: const Color(0xFF0F172A),
          primaryColor: const Color(0xFF3B82F6),
          
          textTheme: GoogleFonts.poppinsTextTheme().apply(
            bodyColor: Colors.white,
            displayColor: Colors.white,
          ),
          
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF3B82F6),
            brightness: Brightness.dark,
          ),
          
          useMaterial3: true,
          appBarTheme: const AppBarTheme(
            backgroundColor: Color(0xFF1E293B),
            elevation: 0,
          ),
        ),

        home: StreamBuilder<User?>(
          stream: FirebaseAuth.instance.authStateChanges(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const SplashScreen();
            }
            
            if (snapshot.hasData && snapshot.data != null) {
              return const HomeShell();
            }
            
            return const LoginScreen();
          },
        ),

        routes: {
          '/login': (context) => const LoginScreen(),
          '/home': (context) => const HomeShell(),
        },
      ),
    );
  }
}