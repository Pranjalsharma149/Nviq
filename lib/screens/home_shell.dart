import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';

import '../providers/fleet_provider.dart';
import 'dashboard_screen.dart';
import 'live_tracking_screen.dart';
import 'alerts_screen.dart';
import 'support_screen.dart'; // Updated import
import 'settings_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _currentIndex = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // IndexedStack keeps the screens "alive" in the background
      body: IndexedStack(
        index: _currentIndex,
        children: [
          const DashboardScreen(),
          const LiveTrackingScreen(vehicles: []), 
          const AlertsScreen(),
          const SupportScreen(), // Replaced ProfileScreen with SupportScreen
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: const Color(0xff1E293B),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.3),
              blurRadius: 20,
              offset: const Offset(0, -5),
            ),
          ],
        ),
        child: Consumer<FleetProvider>(
          builder: (context, fleet, child) {
            return BottomNavigationBar(
              currentIndex: _currentIndex,
              onTap: (index) => setState(() => _currentIndex = index),
              type: BottomNavigationBarType.fixed,
              backgroundColor: Colors.transparent,
              elevation: 0,
              selectedItemColor: const Color(0xff3B82F6),
              unselectedItemColor: Colors.white54,
              selectedLabelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              items: [
                // 1. Dashboard
                const BottomNavigationBarItem(
                  icon: Icon(Icons.dashboard_outlined),
                  activeIcon: Icon(Icons.dashboard),
                  label: 'Dashboard',
                ),

                // 2. Live Map with Dynamic Badge
                BottomNavigationBarItem(
                  icon: Stack(
                    children: [
                      const Icon(Icons.map_outlined),
                      if (fleet.liveVehicles > 0)
                        Positioned(
                          right: 0,
                          top: 0,
                          child: _buildBadge('${fleet.liveVehicles}', Colors.green),
                        ),
                    ],
                  ),
                  activeIcon: Stack(
                    children: [
                      const Icon(Icons.map),
                      if (fleet.liveVehicles > 0)
                        Positioned(
                          right: 0,
                          top: 0,
                          child: _buildBadge('${fleet.liveVehicles}', Colors.green),
                        ),
                    ],
                  ),
                  label: 'Live Map',
                ),

                // 3. Alerts with Severity-Based Badge
                BottomNavigationBarItem(
                  icon: Stack(
                    children: [
                      const Icon(Icons.notifications_outlined),
                      if (fleet.alertCount > 0)
                        Positioned(
                          right: 0,
                          top: 0,
                          child: _buildBadge(
                            '${fleet.alertCount}', 
                            fleet.criticalAlertCount > 0 ? Colors.red : Colors.orange,
                          ),
                        ),
                    ],
                  ),
                  activeIcon: Stack(
                    children: [
                      const Icon(Icons.notifications),
                      if (fleet.alertCount > 0)
                        Positioned(
                          right: 0,
                          top: 0,
                          child: _buildBadge(
                            '${fleet.alertCount}', 
                            fleet.criticalAlertCount > 0 ? Colors.red : Colors.orange,
                          ),
                        ),
                    ],
                  ),
                  label: 'Alerts',
                ),

                // 4. Support (Production Change)
                const BottomNavigationBarItem(
                  icon: Icon(Icons.support_agent_outlined),
                  activeIcon: Icon(Icons.support_agent),
                  label: 'Support',
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  // Helper widget to keep the code clean for badges
  Widget _buildBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xff1E293B), width: 1.5),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 8,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}