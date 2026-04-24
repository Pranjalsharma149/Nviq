// lib/screens/splash_screen.dart
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xff08080c),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 80, height: 80,
              decoration: BoxDecoration(
                color: const Color(0xff3b82f6).withOpacity(0.15),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xff3b82f6).withOpacity(0.3)),
              ),
              child: const Icon(Icons.location_on_rounded,
                  color: Color(0xff3b82f6), size: 40),
            ).animate().fadeIn(duration: 600.ms).scale(),
            const SizedBox(height: 24),
            Text('NVIQ Fleet',
              style: GoogleFonts.poppins(
                color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text('Fleet Intelligence Platform',
              style: GoogleFonts.poppins(color: Colors.white38, fontSize: 13)),
            const SizedBox(height: 48),
            const SizedBox(
              width: 24, height: 24,
              child: CircularProgressIndicator(
                color: Color(0xff3b82f6), strokeWidth: 2)),
          ],
        ),
      ),
    );
  }
}