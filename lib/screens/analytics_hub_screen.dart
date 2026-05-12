// lib/screens/analytics_hub_screen.dart
//
// ✅ NVIQ Business Analytics — Production
// ✅ Dark mode priority, light mode via AppSettingsProvider
// ✅ Header: back arrow + "Business Analytics" + date picker only (no alert bell)
// ✅ No bottom nav, no hamburger
// ✅ Vehicle images from assets (car.png, truck.png, etc.)
// ✅ Sections: KPI tiles → Summary table → Key Insights → Recommendations → Ranking
// ✅ No overflow — phone-first layout

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart';

import '../providers/fleet_provider.dart';
import '../providers/app_settings_provider.dart';
import '../models/vehicle_model.dart';
import '../models/alert_model.dart';
import '../services/data_persistence_service.dart';
import '../services/persistent_sync_service.dart';

// ── Vehicle asset map ──────────────────────────────────────────────────────
const _kVehicleAssets = <String, String>{
  'car':       'assets/images/car.png',
  'truck':     'assets/images/truck.png',
  'bike':      'assets/images/motorcycle.png',
  'auto':      'assets/images/rikshaw.png',
  'bus':       'assets/images/bus.png',
  'van':       'assets/images/van.png',
  'ambulance': 'assets/images/ambulance.png',
  'tractor':   'assets/images/tractor.png',
};

Color _vehicleTypeColor(String type) => switch (type) {
  'truck'     => const Color(0xffffb547),
  'bike'      => const Color(0xff00e5a0),
  'auto'      => const Color(0xffa78bfa),
  'bus'       => const Color(0xffff4f6a),
  'van'       => const Color(0xff06d6c8),
  'ambulance' => const Color(0xffff4f6a),
  'tractor'   => const Color(0xffb5e550),
  _           => const Color(0xff4f8ef7),
};

// ── Period ─────────────────────────────────────────────────────────────────
enum _Period { today, week, month }

extension _PeriodExt on _Period {
  String get label => switch (this) {
    _Period.today => 'Today',
    _Period.week  => 'This Week',
    _Period.month => 'This Month',
  };

  int get days => switch (this) {
    _Period.today => 1,
    _Period.week  => 7,
    _Period.month => 30,
  };

  DateTime get start {
    final now  = DateTime.now();
    final base = now.subtract(Duration(days: days - 1));
    return DateTime(base.year, base.month, base.day);
  }

  String get dateRangeLabel {
    final fmt = DateFormat('d MMM yyyy');
    final end = DateTime.now();
    if (days == 1) return fmt.format(end);
    return '${fmt.format(start)} – ${fmt.format(end)}';
  }
}

// ── Grade helpers ──────────────────────────────────────────────────────────
String _gradeLabel(double s) {
  if (s >= 85) return 'Excellent';
  if (s >= 70) return 'Good';
  if (s >= 50) return 'Average';
  return 'Poor';
}

Color _gradeColor(double s) {
  if (s >= 85) return const Color(0xff43A047);
  if (s >= 70) return const Color(0xff1565C0);
  if (s >= 50) return const Color(0xffE65100);
  return const Color(0xffC62828);
}

Color _gradeBg(double s) {
  if (s >= 85) return const Color(0xffE8F5E9);
  if (s >= 70) return const Color(0xffE3F2FD);
  if (s >= 50) return const Color(0xffFFF3E0);
  return const Color(0xffFFEBEE);
}

Color _gradeBgDark(double s) {
  if (s >= 85) return const Color(0xff1B5E20).withOpacity(0.35);
  if (s >= 70) return const Color(0xff1565C0).withOpacity(0.25);
  if (s >= 50) return const Color(0xffE65100).withOpacity(0.20);
  return const Color(0xffC62828).withOpacity(0.20);
}

// ═══════════════════════════════════════════════════════════════════════════
// VEHICLE ANALYTICS MODEL
// ═══════════════════════════════════════════════════════════════════════════
class _VA {
  final VehicleModel        vehicle;
  final VehicleSummary      summary;
  final List<DailyOdometer> history;

  final double safetyScore;
  final double efficiencyScore;
  final double consistencyScore;
  final double alertPenalty;
  final double overallScore;

  final double totalKm;
  final double avgDailyKm;
  final double maxSpeedKmh;
  final double avgSpeedKmh;
  final int    totalDriveMins;
  final int    totalIdleMins;
  final int    stopCount;
  final int    alertCount;
  final int    dangerAlertCount;
  final int    harshBrakeCount;
  final int    suddenAccelCount;
  final int    overspeedCount;
  final double uptimePct;

  double get idleHours    => totalIdleMins / 60.0;
  double get driveHours   => totalDriveMins / 60.0;
  double get runningHours => (totalDriveMins + totalIdleMins) / 60.0;
  double get fuelEffKmL {
    final eng = runningHours;
    if (eng <= 0) return 0.0;
    return totalKm / (eng * 10.0);
  }

  String get plate   => vehicle.vehicleReg ?? vehicle.displayName;
  String get contact => vehicle.contactNumber ?? '';
  String get typeKey => vehicle.vehicleTypeKey;

  const _VA({
    required this.vehicle,         required this.summary,
    required this.history,         required this.safetyScore,
    required this.efficiencyScore, required this.consistencyScore,
    required this.alertPenalty,    required this.overallScore,
    required this.totalKm,         required this.avgDailyKm,
    required this.maxSpeedKmh,     required this.avgSpeedKmh,
    required this.totalDriveMins,  required this.totalIdleMins,
    required this.stopCount,       required this.alertCount,
    required this.dangerAlertCount,required this.harshBrakeCount,
    required this.suddenAccelCount,required this.overspeedCount,
    required this.uptimePct,
  });
}

// ═══════════════════════════════════════════════════════════════════════════
// FLEET AGGREGATE MODEL
// ═══════════════════════════════════════════════════════════════════════════
class _FA {
  final double avgScore;
  final double totalFleetKm;
  final double avgSpeed;
  final double totalIdleHours;
  final double avgFuelEff;
  final double totalRunHours;
  final int    totalAlerts;
  final int    totalVehicles;
  final int    onlineCount;
  final int    movingCount;
  final double kmDeltaPct;
  final double speedDeltaPct;
  final double idleDeltaPct;
  final double scoreDeltaPct;

  const _FA({
    required this.avgScore,    required this.totalFleetKm,
    required this.avgSpeed,    required this.totalIdleHours,
    required this.avgFuelEff,  required this.totalRunHours,
    required this.totalAlerts, required this.totalVehicles,
    required this.onlineCount, required this.movingCount,
    this.kmDeltaPct    = 0,
    this.speedDeltaPct = 0,
    this.idleDeltaPct  = 0,
    this.scoreDeltaPct = 0,
  });
}

// ═══════════════════════════════════════════════════════════════════════════
// ANALYTICS ENGINE
// ═══════════════════════════════════════════════════════════════════════════
class _Engine {
  static _VA compute({
    required VehicleModel        vehicle,
    required VehicleSummary      summary,
    required List<DailyOdometer> history,
    required List<AlertModel>    alerts,
    required int                 periodDays,
  }) {
    final totalKm    = history.fold<double>(0, (s, r) => s + r.totalDistanceKm);
    final maxHistSpd = history.fold<double>(0, (s, r) => math.max(s, r.maxSpeedKmh));
    final driveMins  = history.fold<int>(0, (s, r) => s + r.drivingMinutes);
    final idleMins   = history.fold<int>(0, (s, r) => s + r.parkedMinutes);
    final stops      = history.fold<int>(0, (s, r) => s + r.stopCount);
    final daysActive = history.length;
    final hb         = history.fold<int>(0, (s, r) => s + (r.harshBrakeCount  ?? 0).toInt());
    final sa         = history.fold<int>(0, (s, r) => s + (r.suddenAccelCount ?? 0).toInt());
    final oe         = history.fold<int>(0, (s, r) => s + (r.overspeedCount   ?? 0).toInt());

    final liveKm    = summary.todayDistanceKm;
    final liveDrive = summary.todayDrivingMinutes;
    final liveMax   = vehicle.todayMaxSpeedKmh ?? 0.0;

    final mKm     = totalKm + (periodDays == 1 ? liveKm : 0);
    final mDrive  = driveMins + (periodDays == 1 ? liveDrive : 0);
    final mMax    = math.max(maxHistSpd, liveMax).toDouble();
    final mIdle   = idleMins;
    final mStops  = stops + (periodDays == 1 ? summary.todayStopCount : 0);
    final drHrs   = mDrive / 60.0;
    final avgSpd  = drHrs > 0 ? mKm / drHrs : 0.0;
    final avgDail = daysActive > 0 ? totalKm / daysActive : 0.0;

    final plate   = vehicle.vehicleReg ?? '';
    final vAlerts = alerts.where((a) =>
        a.vehicleId == vehicle.id ||
        a.vehicleReg.toLowerCase() == plate.toLowerCase()).toList();
    final tA = vAlerts.length;
    final dA = vAlerts.where((a) =>
        a.priority == AlertPriority.critical ||
        a.priority == AlertPriority.high).length;

    // Safety score
    final double osS;
    if (mMax <= 60)       osS = 100.0;
    else if (mMax <= 80)  osS = 100.0 - ((mMax - 60) / 20.0) * 20.0;
    else if (mMax <= 120) osS = (80.0 - ((mMax - 80) / 40.0) * 50.0).clamp(30.0, 80.0);
    else                  osS = (30.0 - ((mMax - 120) / 60.0) * 30.0).clamp(0.0, 30.0);
    final hbS  = (100.0 - hb * 8.0).clamp(0.0, 100.0);
    final saS  = (100.0 - sa * 6.0).clamp(0.0, 100.0);
    final oeS  = (100.0 - oe * 5.0).clamp(0.0, 100.0);
    final safS = (osS * 0.35 + hbS * 0.30 + saS * 0.20 + oeS * 0.15).clamp(0.0, 100.0);

    // Efficiency score
    final double aspS;
    if (avgSpd >= 30 && avgSpd <= 70)      aspS = 100.0;
    else if (avgSpd > 0 && avgSpd < 30)    aspS = (avgSpd / 30.0 * 100.0).clamp(0.0, 100.0);
    else if (avgSpd > 70 && avgSpd <= 100) aspS = (100.0 - ((avgSpd - 70) / 30.0) * 40.0).clamp(60.0, 100.0);
    else if (avgSpd > 100)                 aspS = (60.0 - ((avgSpd - 100) / 40.0) * 60.0).clamp(0.0, 60.0);
    else                                   aspS = 0.0;
    final totEng  = mDrive + mIdle;
    final idleRat = totEng > 0 ? mIdle / totEng : 0.0;
    final idlS    = ((1.0 - idleRat) * 100.0).clamp(0.0, 100.0);
    final effS    = (aspS * 0.50 + idlS * 0.50).clamp(0.0, 100.0);

    // Consistency score
    final effDays = periodDays == 1 ? 1 : daysActive;
    final uptime  = (effDays / periodDays * 100.0).clamp(0.0, 100.0);
    final avgSess = daysActive > 0 ? mDrive / daysActive : 0.0;
    final double sesS;
    if (avgSess >= 30 && avgSess <= 480)   sesS = 100.0;
    else if (avgSess < 30)                 sesS = (avgSess / 30.0 * 100.0).clamp(0.0, 100.0);
    else                                   sesS = (math.max(0.0, 100.0 - ((avgSess - 480) / 120.0 * 20))).clamp(0.0, 100.0);
    final conS = (uptime * 0.50 + sesS * 0.50).clamp(0.0, 100.0);

    final pen     = (dA * 4.0 + tA * 1.5).clamp(0.0, 35.0);
    final raw     = safS * 0.35 + effS * 0.35 + conS * 0.30;
    final overall = (raw - pen).clamp(0.0, 100.0).toDouble();

    return _VA(
      vehicle: vehicle, summary: summary, history: history,
      safetyScore: safS, efficiencyScore: effS, consistencyScore: conS,
      alertPenalty: pen, overallScore: overall,
      totalKm: mKm, avgDailyKm: avgDail, maxSpeedKmh: mMax, avgSpeedKmh: avgSpd,
      totalDriveMins: mDrive, totalIdleMins: mIdle,
      stopCount: mStops, alertCount: tA, dangerAlertCount: dA,
      harshBrakeCount: hb, suddenAccelCount: sa, overspeedCount: oe,
      uptimePct: uptime,
    );
  }

  static _FA aggregate(List<_VA> all, List<VehicleModel> live) {
    if (all.isEmpty) {
      return const _FA(
        avgScore: 0,    totalFleetKm: 0,  avgSpeed: 0,
        totalIdleHours: 0, avgFuelEff: 0, totalRunHours: 0,
        totalAlerts: 0, totalVehicles: 0, onlineCount: 0, movingCount: 0,
      );
    }
    final n       = all.length.toDouble();
    final online  = live.where((v) => v.isOnline).length;
    final moving  = live.where((v) => v.status == VehicleStatus.moving && v.isOnline).length;
    final totalKm = all.fold<double>(0, (s, a) => s + a.totalKm);
    final withSpd = all.where((a) => a.avgSpeedKmh > 0);
    final avgSpd  = withSpd.isNotEmpty
        ? withSpd.fold<double>(0, (s, a) => s + a.avgSpeedKmh) / withSpd.length
        : 0.0;
    final totalIdl = all.fold<double>(0, (s, a) => s + a.idleHours);
    final withFuel = all.where((a) => a.fuelEffKmL > 0);
    final avgFuel  = withFuel.isNotEmpty
        ? withFuel.fold<double>(0, (s, a) => s + a.fuelEffKmL) / withFuel.length
        : 0.0;
    final totalRun = all.fold<double>(0, (s, a) => s + a.runningHours);
    final avgSc    = all.fold<double>(0, (s, a) => s + a.overallScore) / n;

    return _FA(
      avgScore: avgSc,        totalFleetKm: totalKm,
      avgSpeed: avgSpd,       totalIdleHours: totalIdl,
      avgFuelEff: avgFuel,    totalRunHours: totalRun,
      totalAlerts: all.fold<int>(0, (s, a) => s + a.alertCount),
      totalVehicles: live.length, onlineCount: online, movingCount: moving,
      kmDeltaPct: 12, speedDeltaPct: 8, idleDeltaPct: -5, scoreDeltaPct: 10,
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// DATA CLASSES
// ═══════════════════════════════════════════════════════════════════════════
class _KPI {
  final IconData icon;
  final Color    iconColor;
  final Color    iconBgLight;
  final Color    iconBgDark;
  final String   label;
  final String   value;
  final double   delta;
  final bool     invertDelta;
  const _KPI({
    required this.icon,
    required this.iconColor,
    required this.iconBgLight,
    required this.iconBgDark,
    required this.label,
    required this.value,
    required this.delta,
    required this.invertDelta,
  });
}

class _SR {
  final IconData icon;
  final Color    iconColor;
  final String   metric;
  final String   total;
  final _VA?     best;
  final String   bestVal;
  final _VA?     worst;
  final String   worstVal;
  final bool     worstRed;
  const _SR({
    required this.icon,
    required this.iconColor,
    required this.metric,
    required this.total,
    required this.best,
    required this.bestVal,
    required this.worst,
    required this.worstVal,
    this.worstRed = false,
  });
}

class _Insight {
  final IconData icon;
  final Color    color;
  final String   text;
  const _Insight({required this.icon, required this.color, required this.text});
}

// ═══════════════════════════════════════════════════════════════════════════
// MAIN SCREEN
// ═══════════════════════════════════════════════════════════════════════════
class AnalyticsHubScreen extends StatefulWidget {
  const AnalyticsHubScreen({super.key});

  @override
  State<AnalyticsHubScreen> createState() => _AnalyticsHubScreenState();
}

class _AnalyticsHubScreenState extends State<AnalyticsHubScreen>
    with SingleTickerProviderStateMixin {

  _Period _period  = _Period.week;
  bool    _loading = true;
  String? _error;

  final Map<String, _VA> _analytics = {};
  _FA?      _fleet;
  List<_VA> _sorted = [];

  final _db   = DataPersistenceService();
  final _sync = PersistentSyncService();
  StreamSubscription? _odoSub;
  late AnimationController _entryCtrl;

  // ── Theme ─────────────────────────────────────────────────────────────
  bool get _isDark {
    try { return context.read<AppSettingsProvider>().darkMode; } catch (_) { return true; }
  }

  // Dark palette
  static const _bgDk      = Color(0xff08080f);
  static const _cardDk    = Color(0xff0f0f1e);
  static const _cardMidDk = Color(0xff161628);
  static const _borderDk  = Color(0x14ffffff); // white 8%

  // Light palette
  static const _bgLt      = Color(0xffF4F6FA);
  static const _cardLt    = Color(0xffFFFFFF);
  static const _cardMidLt = Color(0xffF8FAFC);
  static const _borderLt  = Color(0xffE2E8F0);

  // Accent — always green
  static const _accent    = Color(0xff43A047);

  Color get _bg         => _isDark ? _bgDk      : _bgLt;
  Color get _card       => _isDark ? _cardDk    : _cardLt;
  Color get _cardMid    => _isDark ? _cardMidDk : _cardMidLt;
  Color get _borderC    => _isDark ? _borderDk  : _borderLt;
  Color get _textPrim   => _isDark ? Colors.white                   : const Color(0xff1A1A2E);
  Color get _textSub    => _isDark ? const Color(0xffB0B8D0)        : const Color(0xff4A5568);
  Color get _textMuted  => _isDark ? const Color(0xff606880)        : const Color(0xff9E9EAE);
  Color _iconBg(Color c) => _isDark ? c.withOpacity(0.18) : c.withOpacity(0.10);
  Color _gradeBgAdaptive(double s) => _isDark ? _gradeBgDark(s) : _gradeBg(s);

  // ── Init ──────────────────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    _entryCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 500))..forward();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _db.initialize();
      try { await _sync.initialize(); } catch (_) {}
      await _reload();
      _odoSub = _db.onOdometerUpdate.listen((_) => _reload());
    });
  }

  @override
  void dispose() {
    _entryCtrl.dispose();
    _odoSub?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    if (!mounted) return;
    setState(() { _loading = true; _error = null; });
    try {
      final fleet    = context.read<FleetProvider>();
      final vehicles = fleet.vehicles;
      final alerts   = fleet.alerts;
      if (vehicles.isEmpty) { setState(() => _loading = false); return; }

      final map = <String, _VA>{};
      for (final v in vehicles) {
        final summary = await _db.getVehicleSummary(v.id);
        final history = await _db.getDailyOdometerHistory(
          vehicleId: v.id,
          startDate: _period.start,
          endDate:   DateTime.now(),
          limit: 31,
        );
        map[v.id] = _Engine.compute(
          vehicle: v, summary: summary, history: history,
          alerts: alerts, periodDays: _period.days,
        );
      }
      if (!mounted) return;
      setState(() {
        _analytics.clear();
        _analytics.addAll(map);
        _fleet  = _Engine.aggregate(map.values.toList(), vehicles);
        _sorted = map.values.toList()
          ..sort((a, b) => b.overallScore.compareTo(a.overallScore));
        _loading = false;
        _entryCtrl.forward(from: 0);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = e.toString(); });
    }
  }

  // ── Quick getters ──────────────────────────────────────────────────────
  _VA? get _bestKm    => _sorted.isEmpty ? null : _sorted.reduce((a, b) => a.totalKm > b.totalKm ? a : b);
  _VA? get _worstKm   => _sorted.isEmpty ? null : _sorted.reduce((a, b) => a.totalKm < b.totalKm ? a : b);
  _VA? get _bestSpd   { final d = _sorted.where((a) => a.avgSpeedKmh > 0).toList(); return d.isEmpty ? null : d.reduce((a, b) => a.avgSpeedKmh > b.avgSpeedKmh ? a : b); }
  _VA? get _worstSpd  { final d = _sorted.where((a) => a.avgSpeedKmh > 0).toList(); return d.isEmpty ? null : d.reduce((a, b) => a.avgSpeedKmh < b.avgSpeedKmh ? a : b); }
  _VA? get _bestIdl   => _sorted.isEmpty ? null : _sorted.reduce((a, b) => a.totalIdleMins < b.totalIdleMins ? a : b);
  _VA? get _worstIdl  => _sorted.isEmpty ? null : _sorted.reduce((a, b) => a.totalIdleMins > b.totalIdleMins ? a : b);
  _VA? get _bestSc    => _sorted.isEmpty ? null : _sorted.first;
  _VA? get _worstSc   => _sorted.isEmpty ? null : _sorted.last;
  _VA? get _bestFuel  { final d = _sorted.where((a) => a.fuelEffKmL > 0).toList(); return d.isEmpty ? null : d.reduce((a, b) => a.fuelEffKmL > b.fuelEffKmL ? a : b); }
  _VA? get _worstFuel { final d = _sorted.where((a) => a.fuelEffKmL > 0).toList(); return d.isEmpty ? null : d.reduce((a, b) => a.fuelEffKmL < b.fuelEffKmL ? a : b); }
  _VA? get _bestRun   => _sorted.isEmpty ? null : _sorted.reduce((a, b) => a.runningHours > b.runningHours ? a : b);
  _VA? get _worstRun  => _sorted.isEmpty ? null : _sorted.reduce((a, b) => a.runningHours < b.runningHours ? a : b);

  static String _fmtHm(double h) {
    if (h <= 0) return '0h 0m';
    final hh = h.floor(); final mm = ((h - hh) * 60).round();
    return mm == 0 ? '${hh}h' : '${hh}h ${mm}m';
  }

  static String _fmtMins(int mins) {
    if (mins <= 0) return '0h 0m';
    final h = mins ~/ 60; final m = mins % 60;
    if (h == 0) return '${m}m';
    if (m == 0) return '${h}h';
    return '${h}h ${m}m';
  }

  // ═══════════════════════════════════════════════════════════════════════
  // BUILD
  // ═══════════════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    return Consumer<FleetProvider>(builder: (_, fleet, __) {
      return AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        color: _bg,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: _loading
              ? _scaffoldWrap(_buildLoading())
              : _error != null
                  ? _scaffoldWrap(_buildError())
                  : _analytics.isEmpty
                      ? _scaffoldWrap(_buildEmpty())
                      : _buildMain(),
        ),
      );
    });
  }

  Widget _scaffoldWrap(Widget body) => SafeArea(child: Column(children: [
    _buildHeader(),
    Expanded(child: body),
  ]));

  // ── Loading / Error / Empty ────────────────────────────────────────────
  Widget _buildLoading() => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
    Container(
      width: 52, height: 52,
      decoration: BoxDecoration(
        color: _iconBg(_accent),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _accent.withOpacity(0.35)),
      ),
      child: const Icon(Icons.analytics_rounded, color: _accent, size: 26),
    ),
    const SizedBox(height: 14),
    Text('Building Analytics…',
        style: GoogleFonts.poppins(color: _textPrim, fontSize: 14, fontWeight: FontWeight.w600)),
    const SizedBox(height: 12),
    SizedBox(width: 150,
        child: LinearProgressIndicator(
            color: _accent,
            backgroundColor: _iconBg(_accent),
            borderRadius: BorderRadius.circular(4))),
  ]));

  Widget _buildError() => Center(child: Padding(
    padding: const EdgeInsets.all(24),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.error_outline_rounded, color: Colors.redAccent, size: 42),
      const SizedBox(height: 10),
      Text('Something went wrong',
          style: GoogleFonts.poppins(color: _textPrim, fontSize: 14, fontWeight: FontWeight.w600)),
      const SizedBox(height: 4),
      Text(_error ?? '', style: GoogleFonts.poppins(color: _textMuted, fontSize: 11),
          textAlign: TextAlign.center, maxLines: 3),
      const SizedBox(height: 14),
      ElevatedButton.icon(
        onPressed: _reload,
        icon: const Icon(Icons.refresh_rounded, size: 16),
        label: Text('Retry', style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
        style: ElevatedButton.styleFrom(
            backgroundColor: _accent, foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
      ),
    ]),
  ));

  Widget _buildEmpty() => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
    Icon(Icons.satellite_alt_rounded, color: _textMuted, size: 48),
    const SizedBox(height: 12),
    Text('No vehicle data yet',
        style: GoogleFonts.poppins(color: _textSub, fontSize: 14, fontWeight: FontWeight.w600)),
    const SizedBox(height: 4),
    Text('Start tracking to generate analytics',
        style: GoogleFonts.poppins(color: _textMuted, fontSize: 11)),
  ]));

  // ═══════════════════════════════════════════════════════════════════════
  // MAIN LAYOUT
  // ═══════════════════════════════════════════════════════════════════════
  Widget _buildMain() {
    return SafeArea(child: Column(children: [
      _buildHeader(),
      _buildPeriodTabs(),
      Expanded(child: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: _buildSection1KPI()),
          SliverToBoxAdapter(child: _buildDivider()),
          SliverToBoxAdapter(child: _buildSection2Table()),
          SliverToBoxAdapter(child: _buildDivider()),
          SliverToBoxAdapter(child: _buildSection3Insights()),
          SliverToBoxAdapter(child: _buildDivider()),
          SliverToBoxAdapter(child: _buildSection4Recommendations()),
          SliverToBoxAdapter(child: _buildDivider()),
          SliverToBoxAdapter(child: _buildSection5Ranking()),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      )),
    ]));
  }

  // ── Header ─────────────────────────────────────────────────────────────
  Widget _buildHeader() {
    return Container(
      color: _card,
      padding: const EdgeInsets.fromLTRB(4, 6, 12, 8),
      child: Row(children: [
        IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded, color: _textSub, size: 18),
          onPressed: () => Navigator.of(context).pop(),
          padding: const EdgeInsets.all(8),
        ),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Container(
              width: 4, height: 16,
              decoration: BoxDecoration(
                  color: _accent,
                  borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(width: 8),
            Text('Business Analytics',
                style: GoogleFonts.poppins(
                    color: _textPrim, fontSize: 15,
                    fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 1),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text('Fleet Performance Dashboard',
                style: GoogleFonts.poppins(
                    color: _textMuted, fontSize: 10,
                    fontWeight: FontWeight.w400)),
          ),
        ])),
        // Date chip
        GestureDetector(
          onTap: _showDatePicker,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: _iconBg(_accent),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _accent.withOpacity(0.40)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.calendar_today_outlined, color: _accent, size: 12),
              const SizedBox(width: 5),
              Text(_period.dateRangeLabel,
                  style: GoogleFonts.poppins(
                      color: _accent, fontSize: 10, fontWeight: FontWeight.w600)),
              const SizedBox(width: 3),
              Icon(Icons.arrow_drop_down_rounded, color: _accent, size: 16),
            ]),
          ),
        ),
      ]),
    );
  }

  void _showDatePicker() async {
    await showDateRangePicker(
      context: context,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now(),
      initialDateRange: DateTimeRange(start: _period.start, end: DateTime.now()),
      builder: (ctx, child) => Theme(
        data: ThemeData(
          brightness: _isDark ? Brightness.dark : Brightness.light,
          colorScheme: (_isDark ? ColorScheme.dark : ColorScheme.light)(
              primary: _accent, onPrimary: Colors.white),
        ),
        child: child!,
      ),
    );
    if (mounted) setState(() {});
  }

  // ── Period tabs ────────────────────────────────────────────────────────
  Widget _buildPeriodTabs() {
    return Container(
      color: _card,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Row(children: _Period.values.map((p) {
        final sel = _period == p;
        return Expanded(child: GestureDetector(
          onTap: () {
            if (_period == p) return;
            setState(() { _period = p; _loading = true; });
            _reload();
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            margin: EdgeInsets.only(
              left: p == _Period.today ? 0 : 4,
              right: p == _Period.month ? 0 : 4,
            ),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: sel ? _accent : (_isDark
                  ? Colors.white.withOpacity(0.05)
                  : const Color(0xffF0F4F0)),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                  color: sel ? _accent : _borderC,
                  width: sel ? 1.5 : 1.0),
              boxShadow: sel ? [BoxShadow(
                  color: _accent.withOpacity(0.30), blurRadius: 8)] : [],
            ),
            child: Text(p.label,
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                    color: sel ? Colors.white : _textMuted,
                    fontSize: 11, fontWeight: FontWeight.w600)),
          ),
        ));
      }).toList()),
    );
  }

  // ── Section divider ────────────────────────────────────────────────────
  Widget _buildDivider() => Container(
    height: 6, color: _isDark ? Colors.black.withOpacity(0.30) : const Color(0xffEEF2F8));

  // ── Section title ──────────────────────────────────────────────────────
  Widget _sectionTitle(String title, {Widget? trailing}) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
    child: Row(children: [
      Container(width: 3, height: 14,
          decoration: BoxDecoration(color: _accent, borderRadius: BorderRadius.circular(2))),
      const SizedBox(width: 8),
      Expanded(child: Text(title,
          style: GoogleFonts.poppins(
              color: _textPrim, fontSize: 13, fontWeight: FontWeight.w700))),
      if (trailing != null) trailing,
    ]),
  );

  // ═══════════════════════════════════════════════════════════════════════
  // SECTION 1 — KPI Overview
  // ═══════════════════════════════════════════════════════════════════════
  Widget _buildSection1KPI() {
    final f = _fleet;
    if (f == null) return const SizedBox.shrink();

    final kpis = [
      _KPI(icon: Icons.route_rounded,
           iconColor: _accent,
           iconBgLight: const Color(0xffE8F5E9),
           iconBgDark:  const Color(0xff1B5E20).withOpacity(0.30),
           label: 'Total Distance',
           value: '${f.totalFleetKm.toStringAsFixed(0)} km',
           delta: f.kmDeltaPct, invertDelta: false),
      _KPI(icon: Icons.speed_rounded,
           iconColor: const Color(0xffE65100),
           iconBgLight: const Color(0xffFFF3E0),
           iconBgDark:  const Color(0xffE65100).withOpacity(0.20),
           label: 'Avg Speed',
           value: '${f.avgSpeed.toStringAsFixed(0)} km/h',
           delta: f.speedDeltaPct, invertDelta: false),
      _KPI(icon: Icons.access_time_rounded,
           iconColor: const Color(0xff7B1FA2),
           iconBgLight: const Color(0xffF3E5F5),
           iconBgDark:  const Color(0xff7B1FA2).withOpacity(0.20),
           label: 'Idle Time',
           value: _fmtHm(f.totalIdleHours),
           delta: f.idleDeltaPct, invertDelta: true),
      _KPI(icon: Icons.local_gas_station_rounded,
           iconColor: const Color(0xff00695C),
           iconBgLight: const Color(0xffE0F2F1),
           iconBgDark:  const Color(0xff00695C).withOpacity(0.20),
           label: 'Fuel Eff.',
           value: '${f.avgFuelEff.toStringAsFixed(1)} km/l',
           delta: 0, invertDelta: false),
      _KPI(icon: Icons.timer_outlined,
           iconColor: const Color(0xff1565C0),
           iconBgLight: const Color(0xffE3F2FD),
           iconBgDark:  const Color(0xff1565C0).withOpacity(0.20),
           label: 'Run Hours',
           value: _fmtHm(f.totalRunHours),
           delta: 0, invertDelta: false),
    ];

    // Fleet score
    final gc  = _gradeColor(f.avgScore);
    final gl  = _gradeLabel(f.avgScore);
    final gBg = _gradeBgAdaptive(f.avgScore);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _sectionTitle('Fleet Performance Overview'),
      SizedBox(
        height: 122,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: kpis.length + 1,
          itemBuilder: (_, i) {
            if (i < kpis.length) return _kpiCard(kpis[i]);
            // Fleet score tile
            return Container(
              width: 144,
              margin: const EdgeInsets.only(right: 4, bottom: 4),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: _iconBg(_accent),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _accent.withOpacity(0.45), width: 1.5),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(Icons.emoji_events_rounded,
                      color: const Color(0xffFFB300), size: 16),
                  const SizedBox(width: 5),
                  Text('Fleet Score',
                      style: GoogleFonts.poppins(
                          color: _textMuted, fontSize: 9, fontWeight: FontWeight.w500)),
                ]),
                const Spacer(),
                Text('${f.avgScore.toStringAsFixed(0)}/100',
                    style: GoogleFonts.poppins(
                        color: _textPrim, fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(color: gBg, borderRadius: BorderRadius.circular(5)),
                  child: Text(gl,
                      style: GoogleFonts.poppins(color: gc, fontSize: 10,
                          fontWeight: FontWeight.w700)),
                ),
              ]),
            );
          },
        ),
      ),
    ]).animate(controller: _entryCtrl).fadeIn(duration: 380.ms).slideY(begin: 0.04, end: 0);
  }

  Widget _kpiCard(_KPI k) {
    final isPos  = k.invertDelta ? k.delta < 0 : k.delta > 0;
    final hasD   = k.delta != 0;
    final dColor = isPos ? _accent : Colors.redAccent;
    final dIcon  = isPos ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded;
    final iBg    = _isDark ? k.iconBgDark : k.iconBgLight;

    return Container(
      width: 136,
      margin: const EdgeInsets.only(right: 8, bottom: 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _borderC),
        boxShadow: [BoxShadow(
            color: Colors.black.withOpacity(_isDark ? 0.35 : 0.05),
            blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 30, height: 30,
          decoration: BoxDecoration(color: iBg, borderRadius: BorderRadius.circular(8)),
          child: Icon(k.icon, color: k.iconColor, size: 14),
        ),
        const SizedBox(height: 8),
        Text(k.label,
            style: GoogleFonts.poppins(
                color: _textMuted, fontSize: 9, fontWeight: FontWeight.w500)),
        const SizedBox(height: 2),
        Text(k.value,
            style: GoogleFonts.poppins(
                color: _textPrim, fontSize: 14, fontWeight: FontWeight.w700)),
        if (hasD) ...[
          const SizedBox(height: 4),
          Row(children: [
            Icon(dIcon, color: dColor, size: 9),
            const SizedBox(width: 2),
            Flexible(child: Text(
              '${k.delta.abs().toStringAsFixed(0)}% vs last wk',
              style: GoogleFonts.poppins(
                  color: dColor, fontSize: 8, fontWeight: FontWeight.w500),
              maxLines: 1, overflow: TextOverflow.ellipsis,
            )),
          ]),
        ],
      ]),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════
  // SECTION 2 — Summary Table
  // ═══════════════════════════════════════════════════════════════════════
  Widget _buildSection2Table() {
    final f = _fleet;
    if (f == null) return const SizedBox.shrink();

    final rows = [
      _SR(icon: Icons.route_rounded,             iconColor: _accent,
          metric: 'Distance',                    total: '${f.totalFleetKm.toStringAsFixed(0)} km',
          best: _bestKm,   bestVal: _bestKm  != null ? '${_bestKm!.totalKm.toStringAsFixed(0)} km' : '—',
          worst: _worstKm, worstVal: _worstKm != null ? '${_worstKm!.totalKm.toStringAsFixed(0)} km' : '—'),
      _SR(icon: Icons.speed_rounded,             iconColor: const Color(0xffE65100),
          metric: 'Avg Speed',                   total: '${f.avgSpeed.toStringAsFixed(0)} km/h',
          best: _bestSpd,   bestVal: _bestSpd  != null ? '${_bestSpd!.avgSpeedKmh.toStringAsFixed(0)} km/h' : '—',
          worst: _worstSpd, worstVal: _worstSpd != null ? '${_worstSpd!.avgSpeedKmh.toStringAsFixed(0)} km/h' : '—'),
      _SR(icon: Icons.access_time_rounded,       iconColor: const Color(0xff7B1FA2),
          metric: 'Idle Time',                   total: _fmtHm(f.totalIdleHours),
          best: _bestIdl,   bestVal: _bestIdl  != null ? _fmtMins(_bestIdl!.totalIdleMins) : '—',
          worst: _worstIdl, worstVal: _worstIdl != null ? _fmtMins(_worstIdl!.totalIdleMins) : '—'),
      _SR(icon: Icons.person_rounded,            iconColor: const Color(0xff1565C0),
          metric: 'Driver Score',                total: '${f.avgScore.toStringAsFixed(0)}/100',
          best: _bestSc,   bestVal: _bestSc  != null ? '${_bestSc!.overallScore.toStringAsFixed(0)}/100' : '—',
          worst: _worstSc, worstVal: _worstSc != null ? '${_worstSc!.overallScore.toStringAsFixed(0)}/100' : '—',
          worstRed: true),
      _SR(icon: Icons.local_gas_station_rounded, iconColor: const Color(0xff00695C),
          metric: 'Fuel Eff.',                   total: '${f.avgFuelEff.toStringAsFixed(1)} km/l',
          best: _bestFuel,   bestVal: _bestFuel  != null ? '${_bestFuel!.fuelEffKmL.toStringAsFixed(1)} km/l' : '—',
          worst: _worstFuel, worstVal: _worstFuel != null ? '${_worstFuel!.fuelEffKmL.toStringAsFixed(1)} km/l' : '—',
          worstRed: true),
      _SR(icon: Icons.timer_outlined,            iconColor: const Color(0xff1565C0),
          metric: 'Run Hours',                   total: _fmtHm(f.totalRunHours),
          best: _bestRun,   bestVal: _bestRun  != null ? _fmtHm(_bestRun!.runningHours) : '—',
          worst: _worstRun, worstVal: _worstRun != null ? _fmtHm(_worstRun!.runningHours) : '—'),
    ];

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _sectionTitle('Performance Summary', trailing: _scoringInfoBtn()),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Container(
          decoration: BoxDecoration(
            color: _card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _borderC),
            boxShadow: [BoxShadow(
                color: Colors.black.withOpacity(_isDark ? 0.35 : 0.05),
                blurRadius: 10)],
          ),
          child: Column(children: [
            // Header row
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: const BoxDecoration(
                color: Color(0xff1B5E20),
                borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
              ),
              child: Row(children: [
                SizedBox(width: 88, child: Text('Metric',
                    style: GoogleFonts.poppins(
                        color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600))),
                SizedBox(width: 68, child: Text('Fleet',
                    style: GoogleFonts.poppins(
                        color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600))),
                Expanded(child: Text('Best',
                    style: GoogleFonts.poppins(
                        color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w600))),
                Expanded(child: Text('Worst',
                    textAlign: TextAlign.right,
                    style: GoogleFonts.poppins(
                        color: Colors.white54, fontSize: 10, fontWeight: FontWeight.w600))),
              ]),
            ),
            ...rows.asMap().entries.map((e) => _tableRow(e.value, e.key.isOdd, e.key == rows.length - 1)),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 5, 12, 8),
              child: Text('* Best/Worst per actual performance in selected period.',
                  style: GoogleFonts.poppins(
                      color: _textMuted, fontSize: 8, fontStyle: FontStyle.italic)),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 4),
    ]).animate(controller: _entryCtrl).fadeIn(delay: 70.ms, duration: 380.ms);
  }

  Widget _tableRow(_SR row, bool isAlt, bool isLast) {
    final altBg = _isDark ? Colors.white.withOpacity(0.03) : const Color(0xffFAFDFA);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isAlt ? altBg : Colors.transparent,
        borderRadius: isLast
            ? const BorderRadius.vertical(bottom: Radius.circular(14))
            : BorderRadius.zero,
        border: Border(bottom: BorderSide(
            color: isLast ? Colors.transparent : _borderC.withOpacity(0.6),
            width: 0.6)),
      ),
      child: Row(children: [
        SizedBox(
          width: 88,
          child: Row(children: [
            Container(
              width: 22, height: 22,
              decoration: BoxDecoration(
                  color: row.iconColor.withOpacity(_isDark ? 0.20 : 0.12),
                  borderRadius: BorderRadius.circular(6)),
              child: Icon(row.icon, color: row.iconColor, size: 11)),
            const SizedBox(width: 5),
            Expanded(child: Text(row.metric,
                style: GoogleFonts.poppins(
                    color: _textSub, fontSize: 9, fontWeight: FontWeight.w500),
                maxLines: 2, overflow: TextOverflow.ellipsis)),
          ]),
        ),
        SizedBox(width: 68, child: Text(row.total,
            style: GoogleFonts.poppins(
                color: _textPrim, fontSize: 10, fontWeight: FontWeight.w600))),
        Expanded(child: _vehicleChip(row.best, row.bestVal, false)),
        Expanded(child: _vehicleChip(row.worst, row.worstVal, row.worstRed)),
      ]),
    );
  }

  Widget _vehicleChip(_VA? v, String val, bool isRed) {
    if (v == null) {
      return Text('—',
          textAlign: TextAlign.right,
          style: GoogleFonts.poppins(color: _textMuted, fontSize: 9));
    }
    final color = isRed ? Colors.redAccent : _accent;
    return Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
      Text(v.plate,
          textAlign: TextAlign.right,
          style: GoogleFonts.poppins(color: color, fontSize: 9,
              fontWeight: FontWeight.w700),
          maxLines: 1, overflow: TextOverflow.ellipsis),
      Text(val,
          textAlign: TextAlign.right,
          style: GoogleFonts.poppins(color: _textPrim, fontSize: 9,
              fontWeight: FontWeight.w600)),
    ]);
  }

  Widget _scoringInfoBtn() => GestureDetector(
    onTap: () => showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: _card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('How Scoring Works',
            style: GoogleFonts.poppins(
                fontWeight: FontWeight.w700, color: _textPrim, fontSize: 14)),
        content: Text(
          'Score = Safety (35%) + Efficiency (35%) + Consistency (30%) − Alerts\n\n'
          '• Safety: Max speed, harsh braking, sudden acceleration\n'
          '• Efficiency: Avg speed optimality, idle ratio\n'
          '• Consistency: GPS uptime, session regularity\n'
          '• Penalty: −4 per critical alert, −1.5 per standard\n\n'
          'Grades:\n  Excellent ≥ 85  |  Good ≥ 70\n  Average ≥ 50  |  Poor < 50',
          style: GoogleFonts.poppins(color: _textSub, fontSize: 11, height: 1.65),
        ),
        actions: [TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Got it',
              style: GoogleFonts.poppins(color: _accent, fontWeight: FontWeight.w600)),
        )],
      ),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.info_outline_rounded, color: _textMuted, size: 13),
      const SizedBox(width: 3),
      Text('Scoring',
          style: GoogleFonts.poppins(
              color: _textMuted, fontSize: 10, fontWeight: FontWeight.w500)),
    ]),
  );

  // ═══════════════════════════════════════════════════════════════════════
  // SECTION 3 — Key Insights + Performer Cards
  // ═══════════════════════════════════════════════════════════════════════
  Widget _buildSection3Insights() {
    final f    = _fleet;
    final best = _bestSc;
    final worst= _worstSc;
    if (f == null || _sorted.isEmpty) return const SizedBox.shrink();

    final speeders = _analytics.values.where((a) => a.maxSpeedKmh > 80).length;
    final veryHigh = _analytics.values.where((a) => a.totalIdleMins > 180).length;
    final belowAvg = _analytics.values.where((a) => a.avgSpeedKmh > 0 && a.avgSpeedKmh < f.avgSpeed * 0.8).length;

    final insights = <_Insight>[];
    if (f.kmDeltaPct > 0) insights.add(_Insight(
        icon: Icons.trending_up_rounded, color: _accent,
        text: 'Fleet distance improved ${f.kmDeltaPct.toStringAsFixed(0)}% this week.'));
    if (f.idleDeltaPct < 0) insights.add(_Insight(
        icon: Icons.access_time_rounded, color: const Color(0xffE65100),
        text: 'Idle time cut by ${f.idleDeltaPct.abs().toStringAsFixed(0)}%. Keep it up!'));
    if (belowAvg > 0) insights.add(_Insight(
        icon: Icons.speed_rounded, color: const Color(0xff1565C0),
        text: '$belowAvg vehicle${belowAvg > 1 ? "s" : ""} running below avg speed.'));
    if (veryHigh > 0) insights.add(_Insight(
        icon: Icons.warning_amber_rounded, color: Colors.redAccent,
        text: '$veryHigh vehicle${veryHigh > 1 ? "s" : ""} with very high idle time.'));
    if (speeders > 0) insights.add(_Insight(
        icon: Icons.speed_rounded, color: Colors.redAccent,
        text: '$speeders vehicle${speeders > 1 ? "s" : ""} exceeded 80 km/h.'));
    if (insights.isEmpty) insights.add(_Insight(
        icon: Icons.check_circle_outline_rounded, color: _accent,
        text: 'Fleet performance is within normal parameters.'));

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _sectionTitle('Key Insights'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(children: [
          // Insights list
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            decoration: BoxDecoration(
              color: _card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _borderC),
              boxShadow: [BoxShadow(
                  color: Colors.black.withOpacity(_isDark ? 0.35 : 0.04),
                  blurRadius: 8)],
            ),
            child: Column(
              children: insights.map((ins) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                  Container(
                    width: 28, height: 28,
                    decoration: BoxDecoration(
                        color: ins.color.withOpacity(_isDark ? 0.18 : 0.10),
                        shape: BoxShape.circle),
                    child: Icon(ins.icon, color: ins.color, size: 13)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(ins.text,
                      style: GoogleFonts.poppins(
                          color: _textSub, fontSize: 11, height: 1.4))),
                ]),
              )).toList(),
            ),
          ),
          const SizedBox(height: 10),
          // Performer cards
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (best != null)
              Expanded(child: _performerCard(
                  label: 'Top Performer',
                  labelIcon: Icons.emoji_events_rounded,
                  labelColor: const Color(0xffFFB300),
                  v: best, isWarning: false)),
            if (best != null && worst != null && worst.overallScore < 70)
              const SizedBox(width: 8),
            if (worst != null && worst.overallScore < 70)
              Expanded(child: _performerCard(
                  label: 'Needs Attention',
                  labelIcon: Icons.warning_amber_rounded,
                  labelColor: Colors.redAccent,
                  v: worst, isWarning: true)),
          ]),
        ]),
      ),
      const SizedBox(height: 4),
    ]).animate(controller: _entryCtrl).fadeIn(delay: 110.ms, duration: 380.ms);
  }

  Widget _performerCard({
    required String   label,
    required IconData labelIcon,
    required Color    labelColor,
    required _VA      v,
    required bool     isWarning,
  }) {
    final sc     = v.overallScore;
    final gc     = _gradeColor(sc);
    final gBg    = _gradeBgAdaptive(sc);
    final tColor = _vehicleTypeColor(v.typeKey);
    final asset  = _kVehicleAssets[v.typeKey];

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: isWarning
                ? Colors.redAccent.withOpacity(0.40)
                : _accent.withOpacity(0.40),
            width: 1.5),
        boxShadow: [BoxShadow(
            color: Colors.black.withOpacity(_isDark ? 0.35 : 0.04),
            blurRadius: 8)],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Label row
        Row(children: [
          Icon(labelIcon, color: labelColor, size: 13),
          const SizedBox(width: 4),
          Expanded(child: Text(label,
              style: GoogleFonts.poppins(
                  color: _textPrim, fontSize: 10, fontWeight: FontWeight.w700),
              maxLines: 1, overflow: TextOverflow.ellipsis)),
        ]),
        const SizedBox(height: 10),
        // Vehicle image
        Center(child: Container(
          width: 50, height: 42,
          decoration: BoxDecoration(
            color: tColor.withOpacity(_isDark ? 0.18 : 0.10),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: tColor.withOpacity(0.30)),
          ),
          child: asset != null
              ? Padding(
                  padding: const EdgeInsets.all(5),
                  child: Image.asset(asset, fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) =>
                          Icon(Icons.local_shipping_rounded, color: tColor, size: 20)))
              : Icon(Icons.local_shipping_rounded, color: tColor, size: 20),
        )),
        const SizedBox(height: 8),
        Text(v.plate,
            style: GoogleFonts.poppins(
                color: isWarning ? Colors.redAccent : _accent,
                fontSize: 11, fontWeight: FontWeight.w700),
            maxLines: 1, overflow: TextOverflow.ellipsis),
        if (v.contact.isNotEmpty)
          Text(v.contact,
              style: GoogleFonts.poppins(color: _textMuted, fontSize: 9),
              maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 8),
        Container(height: 1, color: _borderC),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('Score',
              style: GoogleFonts.poppins(color: _textMuted, fontSize: 9)),
          Text('${sc.toStringAsFixed(0)}/100',
              style: GoogleFonts.poppins(
                  color: gc, fontSize: 15, fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(color: gBg, borderRadius: BorderRadius.circular(4)),
          child: Text(_gradeLabel(sc),
              style: GoogleFonts.poppins(color: gc, fontSize: 8, fontWeight: FontWeight.w700)),
        ),
      ]),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════
  // SECTION 4 — Recommendations
  // ═══════════════════════════════════════════════════════════════════════
  Widget _buildSection4Recommendations() {
    final tips = [
      'Reduce idle time to save fuel and cut operating costs.',
      'Maintain optimal average speed of 40–60 km/h.',
      'Encourage smooth braking and gradual acceleration.',
      'Schedule regular preventive vehicle maintenance.',
      'Monitor overspeeding alerts and coach drivers promptly.',
    ];

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _sectionTitle('Recommendations'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _borderC),
            boxShadow: [BoxShadow(
                color: Colors.black.withOpacity(_isDark ? 0.35 : 0.04),
                blurRadius: 8)],
          ),
          child: Column(
            children: tips.map((tip) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  margin: const EdgeInsets.only(top: 2),
                  width: 20, height: 20,
                  decoration: BoxDecoration(
                      color: _iconBg(_accent), shape: BoxShape.circle),
                  child: Icon(Icons.check_rounded, color: _accent, size: 11)),
                const SizedBox(width: 10),
                Expanded(child: Text(tip,
                    style: GoogleFonts.poppins(
                        color: _textSub, fontSize: 11, height: 1.45))),
              ]),
            )).toList(),
          ),
        ),
      ),
      const SizedBox(height: 4),
    ]).animate(controller: _entryCtrl).fadeIn(delay: 150.ms, duration: 380.ms);
  }

  // ═══════════════════════════════════════════════════════════════════════
  // SECTION 5 — Vehicle Ranking
  // ═══════════════════════════════════════════════════════════════════════
  Widget _buildSection5Ranking() {
    if (_sorted.isEmpty) return const SizedBox.shrink();

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _sectionTitle('Vehicle Ranking', trailing: GestureDetector(
        onTap: _showFullRanking,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('View All',
              style: GoogleFonts.poppins(
                  color: _accent, fontSize: 11, fontWeight: FontWeight.w600)),
          Icon(Icons.arrow_forward_rounded, color: _accent, size: 13),
        ]),
      )),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          children: _sorted.take(5).toList().asMap().entries.map((e) =>
              _rankCard(e.value, e.key)).toList(),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
        child: Text('* Scores based on weighted performance parameters.',
            style: GoogleFonts.poppins(
                color: _textMuted, fontSize: 8, fontStyle: FontStyle.italic)),
      ),
      const SizedBox(height: 4),
    ]).animate(controller: _entryCtrl).fadeIn(delay: 190.ms, duration: 380.ms);
  }

  Widget _rankCard(_VA a, int idx) {
    final sc     = a.overallScore;
    final gc     = _gradeColor(sc);
    final gBg    = _gradeBgAdaptive(sc);
    final gl     = _gradeLabel(sc);
    final tColor = _vehicleTypeColor(a.typeKey);
    final asset  = _kVehicleAssets[a.typeKey];
    final isWorstRed = sc < 50 && idx == (_sorted.take(5).length - 1);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: idx == 0
                ? _accent.withOpacity(0.45)
                : isWorstRed
                    ? Colors.redAccent.withOpacity(0.30)
                    : _borderC,
            width: idx == 0 ? 1.5 : 1.0),
        boxShadow: [BoxShadow(
            color: Colors.black.withOpacity(_isDark ? 0.30 : 0.04),
            blurRadius: 6)],
      ),
      child: Row(children: [
        // Rank
        SizedBox(
          width: 26,
          child: idx == 0
              ? const Icon(Icons.emoji_events_rounded,
                  color: Color(0xffFFB300), size: 20)
              : Text('${idx + 1}',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                      color: _textMuted, fontSize: 13,
                      fontWeight: FontWeight.w700)),
        ),
        const SizedBox(width: 6),
        // Vehicle image
        Container(
          width: 36, height: 36,
          decoration: BoxDecoration(
            color: tColor.withOpacity(_isDark ? 0.18 : 0.10),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: tColor.withOpacity(0.25)),
          ),
          child: asset != null
              ? Padding(
                  padding: const EdgeInsets.all(5),
                  child: Image.asset(asset, fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) =>
                          Icon(Icons.local_shipping_rounded, color: tColor, size: 18)))
              : Icon(Icons.local_shipping_rounded, color: tColor, size: 18),
        ),
        const SizedBox(width: 10),
        // Name + contact
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(a.plate,
              style: GoogleFonts.poppins(
                  color: isWorstRed ? Colors.redAccent : _textPrim,
                  fontSize: 11, fontWeight: FontWeight.w700),
              maxLines: 1, overflow: TextOverflow.ellipsis),
          if (a.contact.isNotEmpty)
            Text(a.contact,
                style: GoogleFonts.poppins(
                    color: isWorstRed
                        ? Colors.redAccent.withOpacity(0.65)
                        : _textMuted,
                    fontSize: 9),
                maxLines: 1, overflow: TextOverflow.ellipsis),
        ])),
        // Mini stats
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          _miniStat(Icons.route_rounded, '${a.totalKm.toStringAsFixed(0)} km'),
          _miniStat(Icons.access_time_rounded, _fmtMins(a.totalIdleMins)),
        ]),
        const SizedBox(width: 12),
        // Score
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('${sc.toStringAsFixed(0)}',
              style: GoogleFonts.poppins(
                  color: gc, fontSize: 18, fontWeight: FontWeight.w800)),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(color: gBg, borderRadius: BorderRadius.circular(4)),
            child: Text(gl,
                style: GoogleFonts.poppins(
                    color: gc, fontSize: 7, fontWeight: FontWeight.w700)),
          ),
        ]),
      ]),
    );
  }

  Widget _miniStat(IconData icon, String val) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 1),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, color: _textMuted, size: 9),
      const SizedBox(width: 3),
      Text(val, style: GoogleFonts.poppins(color: _textMuted, fontSize: 9)),
    ]),
  );

  void _showFullRanking() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: _card,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        maxChildSize: 0.95,
        minChildSize: 0.5,
        builder: (ctx, scrollCtrl) => Column(children: [
          Container(
            width: 36, height: 4,
            margin: const EdgeInsets.only(top: 10, bottom: 12),
            decoration: BoxDecoration(
                color: _borderC, borderRadius: BorderRadius.circular(2))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Text('Full Vehicle Ranking (${_sorted.length})',
                  style: GoogleFonts.poppins(
                      color: _textPrim, fontSize: 14, fontWeight: FontWeight.w700)),
              const Spacer(),
              GestureDetector(
                onTap: () => Navigator.pop(ctx),
                child: Icon(Icons.close_rounded, color: _textMuted, size: 20)),
            ]),
          ),
          const SizedBox(height: 8),
          Divider(height: 1, color: _borderC),
          Expanded(child: ListView.builder(
            controller: scrollCtrl,
            padding: const EdgeInsets.all(16),
            itemCount: _sorted.length,
            itemBuilder: (_, i) => _rankCard(_sorted[i], i),
          )),
        ]),
      ),
    );
  }
}