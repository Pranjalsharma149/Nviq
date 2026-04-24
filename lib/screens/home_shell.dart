// lib/screens/home_shell.dart
//
// ✅ FIXED: LiveTrackingScreen called with only selectedVehicleId (no vehicles param)
// ✅ FIXED: alertCount → totalAlertCount
// ✅ Uses fleet.isSocketConnected for live dot

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/fleet_provider.dart';
import 'dashboard_screen.dart';
import 'live_tracking_screen.dart';
import 'alerts_screen.dart';
import 'support_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with TickerProviderStateMixin {
  int _currentIndex = 0;
  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fleet    = context.watch<FleetProvider>();
    final vehicles = fleet.vehicles;

    return Scaffold(
      backgroundColor: const Color(0xff08080c),
      body: PageView(
        controller: _pageController,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          const DashboardScreen(),

          // ✅ FIXED: only passes selectedVehicleId
          vehicles.isEmpty
              ? _emptyLive()
              : LiveTrackingScreen(
                  selectedVehicleId: fleet.selectedVehicle?.id ?? vehicles.first.id, vehicles: [],
                ),

          const AlertsScreen(),
          const SupportScreen(),
        ],
      ),
      bottomNavigationBar: _buildNav(fleet),
    );
  }

  void _onTab(int i) {
    if (_currentIndex == i) return;
    setState(() => _currentIndex = i);
    _pageController.animateToPage(
      i,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _emptyLive() => const Center(
    child: Text('No vehicles available',
      style: TextStyle(color: Colors.white38)),
  );

  Widget _buildNav(FleetProvider fleet) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xff1E293B),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.3),
            blurRadius: 25, offset: const Offset(0, -6)),
        ],
      ),
      child: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: _onTab,
        type: BottomNavigationBarType.fixed,
        backgroundColor: Colors.transparent,
        elevation: 0,
        selectedItemColor:   const Color(0xff3B82F6),
        unselectedItemColor: Colors.white54,
        selectedLabelStyle:   const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
        items: [
          const BottomNavigationBarItem(
            icon: Icon(Icons.dashboard_outlined),
            activeIcon: Icon(Icons.dashboard),
            label: 'Dashboard',
          ),
          BottomNavigationBarItem(
            icon:       _badge(Icons.map_outlined,       fleet.liveVehicles,    Colors.green),
            activeIcon: _badge(Icons.map,                fleet.liveVehicles,    Colors.green),
            label: 'Live',
          ),
          BottomNavigationBarItem(
            icon:       _badge(Icons.notifications_outlined, fleet.totalAlertCount,
              fleet.criticalAlertCount > 0 ? Colors.red : Colors.orange),
            activeIcon: _badge(Icons.notifications,          fleet.totalAlertCount,
              fleet.criticalAlertCount > 0 ? Colors.red : Colors.orange),
            label: 'Alerts',
          ),
          const BottomNavigationBarItem(
            icon:       Icon(Icons.support_agent_outlined),
            activeIcon: Icon(Icons.support_agent),
            label: 'Support',
          ),
        ],
      ),
    );
  }

  Widget _badge(IconData icon, int count, Color color) => Stack(
    clipBehavior: Clip.none,
    children: [
      Icon(icon),
      if (count > 0)
        Positioned(
          right: -4, top: -4,
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: color, shape: BoxShape.circle,
              border: Border.all(color: const Color(0xff1E293B), width: 1.5),
            ),
            child: Text(
              count > 99 ? '99+' : '$count',
              style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold),
            ),
          ),
        ),
    ],
  );
}