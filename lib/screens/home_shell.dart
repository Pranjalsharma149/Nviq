// lib/screens/home_shell.dart

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../providers/fleet_provider.dart';
import 'dashboard_screen.dart' hide LiveTrackingScreen;
import 'live_tracking_screen.dart';
import 'alerts_screen.dart';
import 'support_screen.dart';
import 'analytics_hub_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with TickerProviderStateMixin {
  int _currentIndex = 0; // 0=Dashboard, 1=Alerts, 2=Support
  bool _liveOpen = false; // true = LiveTracking visible, nav hidden

  late AnimationController _nviqPulse;
  late AnimationController _nviqRing;

  final List<GlobalKey<NavigatorState>> _navigatorKeys = [
    GlobalKey<NavigatorState>(), // Tab 0 — Dashboard
    GlobalKey<NavigatorState>(), // Tab 1 — Alerts
    GlobalKey<NavigatorState>(), // Tab 2 — Support
  ];

  @override
  void initState() {
    super.initState();
    _nviqPulse = AnimationController(
        vsync: this, duration: const Duration(seconds: 2))
      ..repeat(reverse: true);
    _nviqRing = AnimationController(
        vsync: this, duration: const Duration(seconds: 3))
      ..repeat();
  }

  @override
  void dispose() {
    _nviqPulse.dispose();
    _nviqRing.dispose();
    super.dispose();
  }

  // ── Open Live Tracking (hides nav bar) ────────────────────────────────────
  void _openLive() {
    final fleet = context.read<FleetProvider>();
    if (fleet.vehicles.isEmpty) return;
    setState(() => _liveOpen = true);
  }

  // ── Close Live Tracking (restores nav bar) ────────────────────────────────
  void _closeLive() {
    setState(() => _liveOpen = false);
  }

  // ── Tab switch ─────────────────────────────────────────────────────────────
  void _onTab(int navIndex) {
    if (navIndex == 1) {
      _openLive();
      return;
    }
    // nav 0→shell 0, nav 2→shell 1, nav 3→shell 2
    final shellIndex = navIndex < 2 ? 0 : navIndex - 1;
    if (_currentIndex == shellIndex) {
      _navigatorKeys[shellIndex].currentState
          ?.popUntil((route) => route.isFirst);
      return;
    }
    setState(() => _currentIndex = shellIndex);
  }

  // nav highlight index
  int get _navIndex {
    switch (_currentIndex) {
      case 0: return 0;
      case 1: return 2;
      case 2: return 3;
      default: return 0;
    }
  }

  // ── Android back-button ────────────────────────────────────────────────────
  Future<bool> _onWillPop() async {
    // If Live is open, close it first
    if (_liveOpen) {
      _closeLive();
      return false;
    }
    final currentNav = _navigatorKeys[_currentIndex].currentState;
    if (currentNav != null && currentNav.canPop()) {
      currentNav.pop();
      return false;
    }
    if (_currentIndex != 0) {
      setState(() => _currentIndex = 0);
      return false;
    }
    return true;
  }

  // ── Open Analytics ─────────────────────────────────────────────────────────
  void _openAnalytics() {
    Navigator.push(
      context,
      PageRouteBuilder(
        pageBuilder: (_, anim, __) => const AnalyticsHubScreen(),
        transitionsBuilder: (_, anim, __, child) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.08),
              end: Offset.zero,
            ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
            child: child,
          ),
        ),
        transitionDuration: const Duration(milliseconds: 400),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  BUILD
  // ══════════════════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    final fleet = context.watch<FleetProvider>();

    return WillPopScope(
      onWillPop: _onWillPop,
      child: Scaffold(
        backgroundColor: const Color(0xff08080c),
        extendBody: true,
        body: Stack(
          children: [
            // ── Shell tabs (always mounted, never destroyed) ───────────────
            IndexedStack(
              index: _currentIndex,
              children: [
                _buildTabNavigator(0, const DashboardScreen()),
                _buildTabNavigator(1, const AlertsScreen()),
                _buildTabNavigator(2, const SupportScreen()),
              ],
            ),

            // ── Live Tracking overlay (no nav bar, back arrow closes it) ───
            if (_liveOpen)
              _LiveTrackingOverlay(
                fleet: fleet,
                onClose: _closeLive,
              ),
          ],
        ),
        // Hide nav bar completely while Live is open
        bottomNavigationBar: _liveOpen ? null : _buildNav(fleet),
      ),
    );
  }

  Widget _buildTabNavigator(int index, Widget rootScreen) {
    return Navigator(
      key: _navigatorKeys[index],
      onGenerateRoute: (settings) => MaterialPageRoute(
        settings: settings,
        builder: (_) => rootScreen,
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  BOTTOM NAV
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildNav(FleetProvider fleet) {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        Container(
          height: 72 + MediaQuery.of(context).padding.bottom,
          decoration: BoxDecoration(
            color: const Color(0xff0d0d1e),
            border: Border(
              top: BorderSide(
                color: Colors.white.withValues(alpha: 0.07),
                width: 1,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 30,
                offset: const Offset(0, -6),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _navItem(
                  navIndex: 0,
                  icon: Icons.dashboard_outlined,
                  activeIcon: Icons.dashboard_rounded,
                  label: 'Dashboard',
                ),
                _navItemBadge(
                  navIndex: 1,
                  icon: Icons.map_outlined,
                  activeIcon: Icons.map_rounded,
                  label: 'Live',
                  count: fleet.liveVehicles,
                  color: Colors.green,
                ),
                const SizedBox(width: 64), // NVIQ gap
                _navItemBadge(
                  navIndex: 2,
                  icon: Icons.notifications_outlined,
                  activeIcon: Icons.notifications_rounded,
                  label: 'Alerts',
                  count: fleet.totalAlertCount,
                  color: fleet.criticalAlertCount > 0
                      ? Colors.red
                      : Colors.orange,
                ),
                _navItem(
                  navIndex: 3,
                  icon: Icons.support_agent_outlined,
                  activeIcon: Icons.support_agent_rounded,
                  label: 'Support',
                ),
              ],
            ),
          ),
        ),

        // Floating NVIQ button
        Positioned(
          top: -28,
          child: GestureDetector(
            onTap: _openAnalytics,
            child: AnimatedBuilder(
              animation: Listenable.merge([_nviqPulse, _nviqRing]),
              builder: (_, __) {
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xff4f8ef7).withValues(
                            alpha: 0.15 + 0.15 * _nviqPulse.value,
                          ),
                          width: 1.5,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 74,
                      height: 74,
                      child: CircularProgressIndicator(
                        value: _nviqRing.value,
                        strokeWidth: 1.5,
                        backgroundColor: Colors.transparent,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          const Color(0xff7c5ff5).withValues(
                            alpha: 0.25 + 0.15 * _nviqPulse.value,
                          ),
                        ),
                      ),
                    ),
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color.lerp(
                              const Color(0xff4f8ef7),
                              Colors.white,
                              0.05 + 0.05 * _nviqPulse.value,
                            )!,
                            const Color(0xff7c5ff5),
                          ],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xff4f8ef7).withValues(
                              alpha: 0.45 + 0.15 * _nviqPulse.value,
                            ),
                            blurRadius: 20 + 8 * _nviqPulse.value,
                            spreadRadius: 2,
                          ),
                          BoxShadow(
                            color: const Color(0xff7c5ff5).withValues(alpha: 0.25),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Center(
                        child: Text(
                          'NViQ',
                          style: GoogleFonts.orbitron(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  //  NAV ITEM HELPERS
  // ══════════════════════════════════════════════════════════════════════════
  Widget _navItem({
    required int navIndex,
    required IconData icon,
    required IconData activeIcon,
    required String label,
  }) {
    final sel = _navIndex == navIndex;
    return GestureDetector(
      onTap: () => _onTab(navIndex),
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 64,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Icon(
                sel ? activeIcon : icon,
                key: ValueKey(sel),
                color: sel ? const Color(0xff4f8ef7) : Colors.white38,
                size: 22,
              ),
            ),
            const SizedBox(height: 3),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 200),
              style: GoogleFonts.rajdhani(
                color: sel ? const Color(0xff4f8ef7) : Colors.white38,
                fontSize: 10,
                fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
              ),
              child: Text(label),
            ),
          ],
        ),
      ),
    );
  }

  Widget _navItemBadge({
    required int navIndex,
    required IconData icon,
    required IconData activeIcon,
    required String label,
    required int count,
    required Color color,
  }) {
    final sel = navIndex != 1 && _navIndex == navIndex;
    return GestureDetector(
      onTap: () => _onTab(navIndex),
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 64,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Icon(
                    sel ? activeIcon : icon,
                    key: ValueKey(sel),
                    color: sel ? const Color(0xff4f8ef7) : Colors.white38,
                    size: 22,
                  ),
                ),
                if (count > 0)
                  Positioned(
                    right: -5,
                    top: -5,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xff0d0d1e),
                          width: 1.5,
                        ),
                      ),
                      child: Text(
                        count > 99 ? '99+' : '$count',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 7,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 3),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 200),
              style: GoogleFonts.rajdhani(
                color: sel ? const Color(0xff4f8ef7) : Colors.white38,
                fontSize: 10,
                fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
              ),
              child: Text(label),
            ),
          ],
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════════════════════
//  Live Tracking Overlay widget
//  Fills the entire Scaffold body, has its own back arrow, no nav bar.
// ════════════════════════════════════════════════════════════════════════════
class _LiveTrackingOverlay extends StatelessWidget {
  final FleetProvider fleet;
  final VoidCallback onClose;

  const _LiveTrackingOverlay({
    required this.fleet,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final vehicles = fleet.vehicles;

    return Scaffold(
      backgroundColor: const Color(0xff08080c),
      // Back arrow in the app bar closes the overlay
      appBar: AppBar(
        backgroundColor: const Color(0xff0d0d1e),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              color: Colors.white70),
          onPressed: onClose,
        ),
        title: Text(
          'Live Tracking',
          style: GoogleFonts.rajdhani(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: vehicles.isEmpty
          ? const Center(
              child: Text(
                'No vehicles available',
                style: TextStyle(color: Colors.white38),
              ),
            )
          : LiveTrackingScreen(
              selectedVehicleId:
                  fleet.selectedVehicle?.id ?? vehicles.first.id,
              vehicles: const [], vehicleId: '',
            ),
    );
  }
}