// lib/screens/alerts_screen.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../providers/fleet_provider.dart';
import '../models/alert_model.dart';

// ── Palette ────────────────────────────────────────────────────────────────────
const _bg     = Color(0xff08080f);
const _card   = Color(0xff10101e);
const _cardMid= Color(0xff16162a);
const _blue   = Color(0xff3b82f6);
const _green  = Color(0xff10b981);

class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});
  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen>
    with SingleTickerProviderStateMixin {

  late TabController _tabs;
  String _searchQuery = '';
  bool   _searchOpen  = false;
  final _searchCtrl   = TextEditingController();
  Timer? _refreshTimer;

  static const _tabLabels = ['All', 'Critical', 'High', 'Medium', 'Low'];

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: _tabLabels.length, vsync: this);

    // Refresh alerts every 30 seconds
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) {
        context.read<FleetProvider>().refreshAlerts();
      }
    });

    // Initial refresh
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<FleetProvider>().refreshAlerts();
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    _searchCtrl.dispose();
    _refreshTimer?.cancel();
    super.dispose();
  }

  AlertPriority? _priority(int i) =>
      i == 0 ? null : AlertPriority.values[i - 1];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: _buildAppBar(),
      body: Column(children: [
        if (_searchOpen) _buildSearchBar(),
        _buildSummaryRow(),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: List.generate(
              _tabLabels.length,
              (i) => _AlertList(
                priority:    _priority(i),
                searchQuery: _searchQuery,
              ),
            ),
          ),
        ),
      ]),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: _bg,
      elevation: 0,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_ios_new_rounded,
          color: Colors.white70, size: 18),
        onPressed: () => Navigator.pop(context),
      ),
      title: Consumer<FleetProvider>(builder: (_, fleet, __) => Column(
        children: [
          Text('Alerts',
            style: GoogleFonts.rajdhani(
              color: Colors.white, fontWeight: FontWeight.w700, fontSize: 20,
              letterSpacing: 0.5)),
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (fleet.unreadAlertCount > 0) ...[
              Container(
                width: 6, height: 6,
                decoration: const BoxDecoration(
                  color: Color(0xffef4444), shape: BoxShape.circle),
              ),
              const SizedBox(width: 4),
            ],
            Text(
              fleet.unreadAlertCount > 0
                ? '${fleet.unreadAlertCount} unread'
                : 'All read',
              style: GoogleFonts.rajdhani(
                color: fleet.unreadAlertCount > 0
                  ? const Color(0xffef4444)
                  : Colors.white38,
                fontSize: 11),
            ),
          ]),
        ],
      )),
      centerTitle: true,
      actions: [
        IconButton(
          icon: Icon(_searchOpen
            ? Icons.search_off_rounded
            : Icons.search_rounded,
            color: Colors.white54, size: 20),
          onPressed: () {
            setState(() {
              _searchOpen = !_searchOpen;
              if (!_searchOpen) {
                _searchQuery = '';
                _searchCtrl.clear();
              }
            });
          },
        ),
        Consumer<FleetProvider>(builder: (_, fleet, __) => PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert_rounded,
            color: Colors.white54, size: 20),
          color: _cardMid,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14)),
          onSelected: (v) async {
            if (v == 'read_all') {
              fleet.markAllAlertsRead();
              fleet.acknowledgeAllAlerts();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(_snack(
                  'All alerts marked as read', _green));
              }
            } else if (v == 'clear_all') {
              final ok = await _confirmDialog(
                'Clear all alerts?',
                'This will permanently remove all alerts.');
              if (ok == true) {
                fleet.clearAllAlerts();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(_snack(
                    'All alerts cleared', Colors.orange));
                }
              }
            } else if (v == 'refresh') {
              fleet.refreshAlerts();
            }
          },
          itemBuilder: (_) => [
            _menuItem('refresh',   Icons.refresh_rounded,    'Refresh'),
            _menuItem('read_all',  Icons.done_all_rounded,   'Mark all read'),
            _menuItem('clear_all', Icons.delete_sweep_rounded,'Clear all',
              color: const Color(0xffef4444)),
          ],
        )),
      ],
      bottom: TabBar(
        controller: _tabs,
        isScrollable: true,
        labelColor: _blue,
        unselectedLabelColor: Colors.white30,
        indicatorColor: _blue,
        indicatorWeight: 2,
        labelStyle: GoogleFonts.rajdhani(
          fontWeight: FontWeight.w700, fontSize: 13, letterSpacing: 0.5),
        unselectedLabelStyle: GoogleFonts.rajdhani(fontSize: 13),
        tabs: _tabLabels.map((l) => Tab(text: l)).toList(),
      ),
    );
  }

  Widget _buildSearchBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: _cardMid,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: TextField(
        controller: _searchCtrl,
        autofocus: true,
        style: GoogleFonts.rajdhani(color: Colors.white, fontSize: 14),
        decoration: InputDecoration(
          hintText: 'Search alerts…',
          hintStyle: GoogleFonts.rajdhani(color: Colors.white30),
          border: InputBorder.none,
          icon: const Icon(Icons.search_rounded,
            color: Colors.white30, size: 18),
        ),
        onChanged: (v) => setState(() => _searchQuery = v.toLowerCase()),
      ),
    );
  }

  Widget _buildSummaryRow() {
    return Consumer<FleetProvider>(builder: (_, fleet, __) {
      final counts = fleet.alertCountsByPriority;
      return Container(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withOpacity(0.06)),
        ),
        child: Row(children: [
          _summaryChip(
            counts[AlertPriority.critical] ?? 0,
            'Critical', const Color(0xffef4444)),
          const SizedBox(width: 8),
          _summaryChip(
            counts[AlertPriority.high]     ?? 0,
            'High',     const Color(0xfff97316)),
          const SizedBox(width: 8),
          _summaryChip(
            counts[AlertPriority.medium]   ?? 0,
            'Medium',   const Color(0xfffbbf24)),
          const SizedBox(width: 8),
          _summaryChip(
            counts[AlertPriority.low]      ?? 0,
            'Low',      _green),
          const Spacer(),
          Text('${fleet.totalAlertCount} total',
            style: GoogleFonts.rajdhani(
              color: Colors.white30, fontSize: 11)),
        ]),
      );
    });
  }

  Widget _summaryChip(int count, String label, Color color) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: color.withOpacity(0.15),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text('$count',
          style: TextStyle(
            color: color, fontSize: 12,
            fontWeight: FontWeight.bold)),
      ),
      const SizedBox(width: 4),
      Text(label,
        style: GoogleFonts.rajdhani(
          color: Colors.white30, fontSize: 10)),
    ],
  );

  PopupMenuItem<String> _menuItem(
      String value, IconData icon, String label,
      {Color color = Colors.white70}) =>
    PopupMenuItem(
      value: value,
      child: Row(children: [
        Icon(icon, color: color, size: 17),
        const SizedBox(width: 10),
        Text(label, style: GoogleFonts.rajdhani(color: color, fontSize: 13)),
      ]),
    );

  Future<bool?> _confirmDialog(String title, String body) =>
    showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: _cardMid,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18)),
        title: Text(title,
          style: GoogleFonts.rajdhani(color: Colors.white,
            fontWeight: FontWeight.w700)),
        content: Text(body,
          style: GoogleFonts.rajdhani(color: Colors.white54)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel',
              style: GoogleFonts.rajdhani(color: Colors.white38))),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Confirm',
              style: GoogleFonts.rajdhani(color: const Color(0xffef4444)))),
        ],
      ),
    );

  SnackBar _snack(String msg, Color color) => SnackBar(
    content: Text(msg,
      style: GoogleFonts.rajdhani(color: Colors.white)),
    behavior: SnackBarBehavior.floating,
    backgroundColor: color.withOpacity(0.85),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    margin: const EdgeInsets.all(12),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Alert list
// ─────────────────────────────────────────────────────────────────────────────
class _AlertList extends StatelessWidget {
  final AlertPriority? priority;
  final String         searchQuery;

  const _AlertList({this.priority, required this.searchQuery});

  @override
  Widget build(BuildContext context) {
    return Consumer<FleetProvider>(builder: (_, fleet, __) {
      if (fleet.alertsLoading) {
        return const Center(
          child: CircularProgressIndicator(color: _blue));
      }

      var alerts = fleet.alertsByPriority(priority);

      // Apply search filter
      if (searchQuery.isNotEmpty) {
        alerts = alerts.where((a) =>
          a.title.toLowerCase().contains(searchQuery)        ||
          a.message.toLowerCase().contains(searchQuery)      ||
          a.vehicleReg.toLowerCase().contains(searchQuery)   ||
          a.displayVehicle.toLowerCase().contains(searchQuery)||
          (a.pocName?.toLowerCase().contains(searchQuery) ?? false)
        ).toList();
      }

      if (alerts.isEmpty) {
        return _buildEmpty(priority, searchQuery);
      }

      return RefreshIndicator(
        color: _blue,
        backgroundColor: _card,
        onRefresh: fleet.refreshAlerts,
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 100),
          itemCount: alerts.length,
          itemBuilder: (_, i) => _AlertCard(alert: alerts[i])
            .animate()
            .fadeIn(delay: (i * 30).ms, duration: 250.ms)
            .slideY(begin: 0.04, end: 0, duration: 250.ms),
        ),
      );
    });
  }

  Widget _buildEmpty(AlertPriority? p, String q) {
    return Center(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.04),
            shape: BoxShape.circle,
          ),
          child: Icon(
            q.isNotEmpty
              ? Icons.search_off_rounded
              : Icons.notifications_off_rounded,
            color: Colors.white12, size: 48),
        ),
        const SizedBox(height: 16),
        Text(
          q.isNotEmpty
            ? 'No results for "$q"'
            : 'No ${p?.name ?? ''} alerts',
          style: GoogleFonts.rajdhani(
            color: Colors.white38, fontSize: 16,
            fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text('All clear ✓',
          style: GoogleFonts.rajdhani(
            color: Colors.white24, fontSize: 13)),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Alert card
// ─────────────────────────────────────────────────────────────────────────────
class _AlertCard extends StatelessWidget {
  final AlertModel alert;
  const _AlertCard({required this.alert});

  @override
  Widget build(BuildContext context) {
    final color = alert.theme.primary;
    final unread = !alert.isRead;

    return Dismissible(
      key: Key(alert.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: const Color(0xffef4444).withOpacity(0.15),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.delete_rounded,
            color: Color(0xffef4444), size: 22),
          const SizedBox(height: 4),
          Text('Remove', style: GoogleFonts.rajdhani(
            color: const Color(0xffef4444), fontSize: 10)),
        ]),
      ),
      onDismissed: (_) {
        HapticFeedback.lightImpact();
        Provider.of<FleetProvider>(context, listen: false)
            .removeAlert(alert.id);
      },
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          Provider.of<FleetProvider>(context, listen: false)
              .acknowledgeAlert(alert.id);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: _card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: unread
                ? color.withOpacity(0.35)
                : Colors.white.withOpacity(0.05),
              width: unread ? 1.0 : 0.5,
            ),
            boxShadow: unread
              ? [BoxShadow(
                  color: color.withOpacity(0.08),
                  blurRadius: 12, offset: const Offset(0, 2))]
              : null,
          ),
          child: Column(children: [
            // ── Main row ──────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [

                // Icon
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(alert.theme.icon, color: color, size: 18),
                ),
                const SizedBox(width: 12),

                // Content
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(
                          child: Text(alert.title,
                            style: GoogleFonts.rajdhani(
                              color: unread ? Colors.white : Colors.white70,
                              fontSize: 14,
                              fontWeight: unread ? FontWeight.w700 : FontWeight.w600,
                              letterSpacing: 0.2),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        ),
                        const SizedBox(width: 8),
                        if (unread)
                          Container(
                            width: 7, height: 7,
                            decoration: BoxDecoration(
                              color: color, shape: BoxShape.circle),
                          ),
                      ]),
                      const SizedBox(height: 4),
                      Text(alert.message,
                        style: GoogleFonts.rajdhani(
                          color: Colors.white, fontSize: 12, height: 1.4),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 8),

                      // ── Meta row ────────────────────────────────────────
                      Wrap(spacing: 6, runSpacing: 4, children: [
                        // Priority badge
                        _badge(alert.priorityLabel, color),
                        // Category badge
                        _badge(alert.theme.categoryLabel,
                          Colors.white30, textColor: Colors.white38),
                        // Speed
                        if (alert.speed != null && alert.speed! > 0)
                          _badge(
                            '${alert.speed!.toStringAsFixed(0)} km/h',
                            Colors.white12, textColor: Colors.white38),
                      ]),
                    ],
                  ),
                ),
              ]),
            ),

            // ── Footer row ────────────────────────────────────────────────
            Container(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Row(children: [
                // Vehicle
                const Icon(Icons.directions_car_rounded,
                  color: Colors.white70, size: 12),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    alert.displayVehicle.isNotEmpty
                      ? '${alert.displayVehicle} · ${alert.vehicleReg}'
                      : alert.vehicleReg,
                    style: GoogleFonts.rajdhani(
                      color: Colors.white30, fontSize: 11),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                ),

                // Driver
                if ((alert.pocName ?? '').isNotEmpty) ...[
                  const Icon(Icons.person_rounded,
                    color: Colors.white70, size: 12),
                  const SizedBox(width: 3),
                  Text(alert.pocName!,
                    style: GoogleFonts.rajdhani(
                      color: Colors.white30, fontSize: 11)),
                  const SizedBox(width: 8),
                ],

                // Time
                const Icon(Icons.access_time_rounded,
                  color: Colors.white70, size: 12),
                const SizedBox(width: 3),
                Text(alert.timeAgo,
                  style: GoogleFonts.rajdhani(
                    color: Colors.white24, fontSize: 11)),

                // Acknowledged tick
                if (alert.isAcknowledged) ...[
                  const SizedBox(width: 8),
                  const Icon(Icons.check_circle_rounded,
                    color: Color(0xff10b981), size: 13),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _badge(String text, Color bg,
      {Color? textColor}) =>
    Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg.withOpacity(bg.opacity < 0.3 ? 1 : 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(text,
        style: TextStyle(
          color:      textColor ?? bg,
          fontSize:   10,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.3)),
    );
}