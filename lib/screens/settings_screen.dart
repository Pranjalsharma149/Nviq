import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool notificationsEnabled = true;
  bool soundAlertsEnabled = true;
  bool locationTrackingEnabled = true;
  bool darkModeEnabled = true;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xff08080c),
      appBar: AppBar(
        title: Text("Settings", style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xff1E293B),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionHeader("Notifications"),
            _buildToggleTile(
              "Push Notifications",
              "Receive alerts for critical events",
              Icons.notifications_active,
              notificationsEnabled,
              (value) => setState(() => notificationsEnabled = value),
            ),
            _buildToggleTile(
              "Sound Alerts",
              "Audio alerts for overspeed & geofence",
              Icons.volume_up,
              soundAlertsEnabled,
              (value) => setState(() => soundAlertsEnabled = value),
            ),
            const SizedBox(height: 24),
            _buildSectionHeader("Tracking"),
            _buildToggleTile(
              "Live Location",
              "Enable real-time GPS tracking",
              Icons.gps_fixed,
              locationTrackingEnabled,
              (value) => setState(() => locationTrackingEnabled = value),
            ),
            const SizedBox(height: 24),
            _buildSectionHeader("Display"),
            _buildToggleTile(
              "Dark Mode",
              "Use dark theme throughout the app",
              Icons.dark_mode,
              darkModeEnabled,
              (value) => setState(() => darkModeEnabled = value),
            ),
            const SizedBox(height: 24),
            _buildSectionHeader("About"),
            _buildInfoTile("Version", "2.1.7", Icons.info_outline),
            _buildInfoTile("Build", "Release", Icons.build),
            const SizedBox(height: 32),
            Center(
              child: Text(
                "© 2025 NVIQ Fleet Systems",
                style: GoogleFonts.poppins(color: Colors.white24, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Text(
        title.toUpperCase(),
        style: GoogleFonts.poppins(
          color: Colors.blueAccent,
          fontSize: 14,
          fontWeight: FontWeight.bold,
          letterSpacing: 1,
        ),
      ),
    );
  }

  Widget _buildToggleTile(String title, String subtitle, IconData icon, bool value, Function(bool) onChanged) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xff12121e),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.05)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.blueAccent.withOpacity(0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: Colors.blueAccent, size: 22),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 15)),
                Text(subtitle, style: GoogleFonts.poppins(color: Colors.white54, fontSize: 12)),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeColor: Colors.blueAccent,
          ),
        ],
      ),
    );
  }

  Widget _buildInfoTile(String title, String value, IconData icon) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xff12121e),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.05)),
      ),
      child: Row(
        children: [
          Icon(icon, color: Colors.blueAccent, size: 22),
          const SizedBox(width: 16),
          Text(title, style: GoogleFonts.poppins(color: Colors.white60, fontSize: 15)),
          const Spacer(),
          Text(value, style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 15)),
        ],
      ),
    );
  }
}