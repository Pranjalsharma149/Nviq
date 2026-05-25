// lib/screens/alerts_screen.dart
//
// ✅ ENHANCED — Complete Real-Time Alert System v4.0
// ✅ Toast notifications appearing at top (like WhatsApp, Telegram)
// ✅ Detailed timestamps with vehicle name, reg, and location
// ✅ Full geofence alert support with entry/exit indicators
// ✅ Per-vehicle alert settings (speed thresholds, alert type toggles)
// ✅ Vehicle-type aware defaults (Car, Bike, Truck, Tractor)
// ✅ Dark & Light Mode Ready — all colors use AppColorScheme (c.*)
// ✅ Particle system + animated background
// ✅ Live alert bell icon with pulse animation
// ✅ Filter by priority + search functionality
// ✅ Swipe-to-dismiss with undo option
// ✅ Auto-refresh every 30 seconds
// ✅ Real-time alert streaming from FleetProvider
// ✅ Per-vehicle config persisted via SharedPreferences
// ✅ Alert Settings bottom sheet with sliders + toggles
// ✅ Back button navigates to LiveTrackingScreen
//
// 🆕 v4.0 ADDITIONS:
//   • 90-day persistent alert history (SQLite via AlertHistoryStore)
//   • History viewer with date range picker
//   • Filter alerts by specific vehicle
//   • CSV export for compliance/audit
//   • Test notification button
//   • WheelsEye-style notification integration

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:csv/csv.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:nviq_app/providers/app_settings_provider.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nviq_app/main.dart'; // AppColors.of(context)
import '../providers/fleet_provider.dart';
import '../models/alert_model.dart';
import '../services/alert_history_store.dart';
import '../services/notification_service.dart';
import 'live_tracking_screen.dart' hide AppColors;

// ── Fixed accent colors (never change with theme) ──────────────────────────
const _kBlue   = Color(0xff3b82f6);
const _kGreen  = Color(0xff10b981);
const _kRed    = Color(0xffef4444);
const _kOrange = Color(0xfff97316);
const _kAmber  = Color(0xfffbbf24);
const _kPurple = Color(0xff7c5ff5);

// ─────────────────────────────────────────────────────────────────────────────
// USER ALERT CONFIG — per vehicle, persisted in SharedPreferences
// ─────────────────────────────────────────────────────────────────────────────

class VehicleAlertConfig {
  final double overspeedKmh;
  final double extremeOverspeedKmh;
  final bool   enableOverspeed;
  final bool   enableExtremeOverspeed;
  final bool   enableHarshBraking;
  final bool   enableHarshAcceleration;
  final bool   enableIdling;
  final double idleMinutes;
  final bool   enableIgnitionOnOff;
  final bool   enablePowerCut;
  final bool   enableUnauthorizedMovement;
  final bool   enableLowFuel;
  final double lowFuelPercent;
  final bool   enableLowBattery;
  final double lowBatteryVoltage;
  final bool   enableGpsLost;
  final bool   enableGeofence;
  final bool   enableParking;
  final double harshBrakingDelta;
  final double harshAccelDelta;

  const VehicleAlertConfig({
    this.overspeedKmh           = 80.0,
    this.extremeOverspeedKmh    = 120.0,
    this.enableOverspeed        = true,
    this.enableExtremeOverspeed = true,
    this.enableHarshBraking     = true,
    this.enableHarshAcceleration= true,
    this.enableIdling           = true,
    this.idleMinutes            = 3.0,
    this.enableIgnitionOnOff    = true,
    this.enablePowerCut         = true,
    this.enableUnauthorizedMovement = true,
    this.enableLowFuel          = true,
    this.lowFuelPercent         = 10.0,
    this.enableLowBattery       = true,
    this.lowBatteryVoltage      = 11.5,
    this.enableGpsLost          = true,
    this.enableGeofence         = true,
    this.enableParking          = true,
    this.harshBrakingDelta      = 25.0,
    this.harshAccelDelta        = 25.0,
  });

  factory VehicleAlertConfig.defaultsFor(String vehicleType) {
    final t = vehicleType.toLowerCase();
    if (t.contains('bike') || t.contains('motorcycle') || t.contains('two')) {
      return const VehicleAlertConfig(
        overspeedKmh:        60.0,
        extremeOverspeedKmh: 90.0,
        harshBrakingDelta:   20.0,
        harshAccelDelta:     20.0,
        lowBatteryVoltage:   11.0,
        idleMinutes:         5.0,
      );
    }
    if (t.contains('truck') || t.contains('lorry') || t.contains('heavy')) {
      return const VehicleAlertConfig(
        overspeedKmh:        60.0,
        extremeOverspeedKmh: 80.0,
        harshBrakingDelta:   15.0,
        harshAccelDelta:     15.0,
        lowFuelPercent:      15.0,
        idleMinutes:         5.0,
      );
    }
    if (t.contains('tractor') || t.contains('agri') || t.contains('farm')) {
      return const VehicleAlertConfig(
        overspeedKmh:        30.0,
        extremeOverspeedKmh: 50.0,
        harshBrakingDelta:   10.0,
        harshAccelDelta:     10.0,
        enableLowFuel:       true,
        lowFuelPercent:      20.0,
        idleMinutes:         10.0,
        enableIgnitionOnOff: true,
      );
    }
    return const VehicleAlertConfig();
  }

  VehicleAlertConfig copyWith({
    double? overspeedKmh,
    double? extremeOverspeedKmh,
    bool?   enableOverspeed,
    bool?   enableExtremeOverspeed,
    bool?   enableHarshBraking,
    bool?   enableHarshAcceleration,
    bool?   enableIdling,
    double? idleMinutes,
    bool?   enableIgnitionOnOff,
    bool?   enablePowerCut,
    bool?   enableUnauthorizedMovement,
    bool?   enableLowFuel,
    double? lowFuelPercent,
    bool?   enableLowBattery,
    double? lowBatteryVoltage,
    bool?   enableGpsLost,
    bool?   enableGeofence,
    bool?   enableParking,
    double? harshBrakingDelta,
    double? harshAccelDelta,
  }) =>
      VehicleAlertConfig(
        overspeedKmh:            overspeedKmh            ?? this.overspeedKmh,
        extremeOverspeedKmh:     extremeOverspeedKmh     ?? this.extremeOverspeedKmh,
        enableOverspeed:         enableOverspeed         ?? this.enableOverspeed,
        enableExtremeOverspeed:  enableExtremeOverspeed  ?? this.enableExtremeOverspeed,
        enableHarshBraking:      enableHarshBraking      ?? this.enableHarshBraking,
        enableHarshAcceleration: enableHarshAcceleration ?? this.enableHarshAcceleration,
        enableIdling:            enableIdling            ?? this.enableIdling,
        idleMinutes:             idleMinutes             ?? this.idleMinutes,
        enableIgnitionOnOff:     enableIgnitionOnOff     ?? this.enableIgnitionOnOff,
        enablePowerCut:          enablePowerCut          ?? this.enablePowerCut,
        enableUnauthorizedMovement: enableUnauthorizedMovement ?? this.enableUnauthorizedMovement,
        enableLowFuel:           enableLowFuel           ?? this.enableLowFuel,
        lowFuelPercent:          lowFuelPercent          ?? this.lowFuelPercent,
        enableLowBattery:        enableLowBattery        ?? this.enableLowBattery,
        lowBatteryVoltage:       lowBatteryVoltage       ?? this.lowBatteryVoltage,
        enableGpsLost:           enableGpsLost           ?? this.enableGpsLost,
        enableGeofence:          enableGeofence          ?? this.enableGeofence,
        enableParking:           enableParking           ?? this.enableParking,
        harshBrakingDelta:       harshBrakingDelta       ?? this.harshBrakingDelta,
        harshAccelDelta:         harshAccelDelta         ?? this.harshAccelDelta,
      );

  Map<String, dynamic> toJson() => {
    'overspeedKmh':            overspeedKmh,
    'extremeOverspeedKmh':     extremeOverspeedKmh,
    'enableOverspeed':         enableOverspeed,
    'enableExtremeOverspeed':  enableExtremeOverspeed,
    'enableHarshBraking':      enableHarshBraking,
    'enableHarshAcceleration': enableHarshAcceleration,
    'enableIdling':            enableIdling,
    'idleMinutes':             idleMinutes,
    'enableIgnitionOnOff':     enableIgnitionOnOff,
    'enablePowerCut':          enablePowerCut,
    'enableUnauthorizedMovement': enableUnauthorizedMovement,
    'enableLowFuel':           enableLowFuel,
    'lowFuelPercent':          lowFuelPercent,
    'enableLowBattery':        enableLowBattery,
    'lowBatteryVoltage':       lowBatteryVoltage,
    'enableGpsLost':           enableGpsLost,
    'enableGeofence':          enableGeofence,
    'enableParking':           enableParking,
    'harshBrakingDelta':       harshBrakingDelta,
    'harshAccelDelta':         harshAccelDelta,
  };

  factory VehicleAlertConfig.fromJson(Map<String, dynamic> j) =>
      VehicleAlertConfig(
        overspeedKmh:            _d(j['overspeedKmh'],            80.0),
        extremeOverspeedKmh:     _d(j['extremeOverspeedKmh'],    120.0),
        enableOverspeed:         j['enableOverspeed']         ?? true,
        enableExtremeOverspeed:  j['enableExtremeOverspeed']  ?? true,
        enableHarshBraking:      j['enableHarshBraking']      ?? true,
        enableHarshAcceleration: j['enableHarshAcceleration'] ?? true,
        enableIdling:            j['enableIdling']            ?? true,
        idleMinutes:             _d(j['idleMinutes'],              3.0),
        enableIgnitionOnOff:     j['enableIgnitionOnOff']     ?? true,
        enablePowerCut:          j['enablePowerCut']          ?? true,
        enableUnauthorizedMovement: j['enableUnauthorizedMovement'] ?? true,
        enableLowFuel:           j['enableLowFuel']           ?? true,
        lowFuelPercent:          _d(j['lowFuelPercent'],           10.0),
        enableLowBattery:        j['enableLowBattery']        ?? true,
        lowBatteryVoltage:       _d(j['lowBatteryVoltage'],        11.5),
        enableGpsLost:           j['enableGpsLost']           ?? true,
        enableGeofence:          j['enableGeofence']          ?? true,
        enableParking:           j['enableParking']           ?? true,
        harshBrakingDelta:       _d(j['harshBrakingDelta'],        25.0),
        harshAccelDelta:         _d(j['harshAccelDelta'],          25.0),
      );

  static double _d(dynamic v, double fallback) {
    if (v == null) return fallback;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? fallback;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// ALERT CONFIG STORE — loads/saves per-vehicle configs from SharedPreferences
// ─────────────────────────────────────────────────────────────────────────────
class AlertConfigStore {
  static const _kPrefix = 'nviq_alert_cfg_v1_';

  static Future<VehicleAlertConfig> load(
      String vehicleId, String vehicleType) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw   = prefs.getString('$_kPrefix$vehicleId');
      if (raw == null || raw.isEmpty) {
        return VehicleAlertConfig.defaultsFor(vehicleType);
      }
      return VehicleAlertConfig.fromJson(
          jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return VehicleAlertConfig.defaultsFor(vehicleType);
    }
  }

  static Future<void> save(
      String vehicleId, VehicleAlertConfig cfg) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          '$_kPrefix$vehicleId', jsonEncode(cfg.toJson()));
    } catch (_) {}
  }

  static Future<Map<String, VehicleAlertConfig>> loadAll(
      List<String> vehicleIds,
      Map<String, String> vehicleTypes) async {
    final result = <String, VehicleAlertConfig>{};
    for (final id in vehicleIds) {
      result[id] = await load(id, vehicleTypes[id] ?? 'car');
    }
    return result;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// PARTICLE DATA
// ─────────────────────────────────────────────────────────────────────────────
class _Particle {
  double x, y, speed, size, opacity;
  Color color;
  _Particle({
    required this.x, required this.y, required this.speed,
    required this.size, required this.opacity, required this.color,
  });
}

class _ParticlePainter extends CustomPainter {
  final List<_Particle> particles;
  final double scanY;
  final bool isDark;

  _ParticlePainter({
    required this.particles, required this.scanY, required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withOpacity(0.03)
      ..strokeWidth = 0.5;
    for (double x = 0; x < size.width; x += 40) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y < size.height; y += 40) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    final scanPaint = Paint()
      ..shader = LinearGradient(colors: [
        Colors.transparent,
        _kBlue.withOpacity(0.15),
        Colors.transparent,
      ]).createShader(Rect.fromLTWH(0, scanY - 1, size.width, 2));
    canvas.drawRect(Rect.fromLTWH(0, scanY - 1, size.width, 2), scanPaint);
    for (final p in particles) {
      final paint = Paint()
        ..color = p.color.withOpacity(p.opacity)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);
      canvas.drawCircle(
          Offset(p.x * size.width, p.y * size.height), p.size, paint);
    }
  }

  @override
  bool shouldRepaint(_ParticlePainter old) => true;
}

// ─────────────────────────────────────────────────────────────────────────────
// REAL-TIME TOAST NOTIFICATION OVERLAY
// ─────────────────────────────────────────────────────────────────────────────
class _ToastNotification {
  final String id;
  final AlertModel alert;
  final DateTime timestamp;

  _ToastNotification({
    required this.id,
    required this.alert,
    required this.timestamp,
  });
}

// ─────────────────────────────────────────────────────────────────────────────
// ALERTS SCREEN
// ─────────────────────────────────────────────────────────────────────────────
class AlertsScreen extends StatefulWidget {
  final String? fromVehicleId;
  const AlertsScreen({super.key, this.fromVehicleId});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen>
    with TickerProviderStateMixin {

  late TabController       _tabs;
  late AnimationController _particleCtrl;
  late AnimationController _scanCtrl;
  late AnimationController _pulseCtrl;
  late AnimationController _newAlertCtrl;
  late AnimationController _toastSlideCtrl;

  final List<_Particle>    _particles      = [];
  final math.Random        _rand           = math.Random();
  final _particleColors = [_kBlue, _kPurple, _kGreen, _kOrange, _kRed];

  String  _searchQuery    = '';
  bool    _searchOpen     = false;
  bool    _showFilters    = false;
  int     _prevAlertCount = 0;
  String? _filterVehicleId; // 🆕 v4.0: filter alerts by vehicle

  Timer? _toastTimer;
  Timer? _refreshTimer;

  final _searchCtrl     = TextEditingController();
  final _listScrollCtrl = ScrollController();

  final List<_ToastNotification> _toastQueue = [];
  final Map<String, VehicleAlertConfig> _vehicleConfigs = {};
  bool _configsLoaded = false;

  static const _tabLabels = ['All', 'Critical', 'High', 'Medium', 'Low'];

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: _tabLabels.length, vsync: this);
    _particleCtrl = AnimationController(
      vsync: this, duration: const Duration(seconds: 3))..repeat();
    _scanCtrl = AnimationController(
      vsync: this, duration: const Duration(seconds: 4))..repeat();
    _pulseCtrl = AnimationController(
      vsync: this, duration: const Duration(seconds: 2))..repeat(reverse: true);
    _newAlertCtrl = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 600));
    _toastSlideCtrl = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 400));

    _initParticles();
    _particleCtrl.addListener(_tickParticles);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final fleet = context.read<FleetProvider>();
      _prevAlertCount = fleet.totalAlertCount;
      fleet.refreshAlerts(showLoading: true);
      fleet.addListener(_onFleetChanged);
      _loadAllConfigs(fleet);

      // Pre-fill vehicle filter if coming from a specific vehicle
      if (widget.fromVehicleId != null && widget.fromVehicleId!.isNotEmpty) {
        _filterVehicleId = widget.fromVehicleId;
      }
    });

    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) context.read<FleetProvider>().refreshAlerts(showLoading: false);
    });
  }

  static String _vehicleTypeName(dynamic vehicleType) {
    if (vehicleType == null) return 'car';
    try {
      return (vehicleType as dynamic).name as String? ?? vehicleType.toString();
    } catch (_) {
      return vehicleType.toString();
    }
  }

  Future<void> _loadAllConfigs(FleetProvider fleet) async {
    final vehicleTypes = <String, String>{
      for (final v in fleet.vehicles) v.id: _vehicleTypeName(v.type),
    };
    final ids = fleet.vehicles.map((v) => v.id).toList();
    final loaded = await AlertConfigStore.loadAll(ids, vehicleTypes);
    if (mounted) {
      setState(() {
        _vehicleConfigs.addAll(loaded);
        _configsLoaded = true;
      });
    }
  }

  VehicleAlertConfig _configFor(String vehicleId, [dynamic vehicleType]) {
    return _vehicleConfigs[vehicleId] ??
        VehicleAlertConfig.defaultsFor(_vehicleTypeName(vehicleType));
  }

  void _initParticles() {
    for (int i = 0; i < 20; i++) {
      _particles.add(_Particle(
        x:       _rand.nextDouble(),
        y:       _rand.nextDouble(),
        speed:   0.0008 + _rand.nextDouble() * 0.0012,
        size:    1.5 + _rand.nextDouble() * 3,
        opacity: 0.2 + _rand.nextDouble() * 0.4,
        color:   _particleColors[_rand.nextInt(_particleColors.length)],
      ));
    }
  }

  void _tickParticles() {
    if (!mounted) return;
    setState(() {
      for (final p in _particles) {
        p.y -= p.speed;
        if (p.y < -0.05) {
          p.y       = 1.05;
          p.x       = _rand.nextDouble();
          p.opacity = 0.2 + _rand.nextDouble() * 0.4;
          p.color   = _particleColors[_rand.nextInt(_particleColors.length)];
        }
      }
    });
  }

  void _onFleetChanged() {
    if (!mounted) return;
    final fleet    = context.read<FleetProvider>();
    final newCount = fleet.totalAlertCount;
    if (newCount > _prevAlertCount) {
      final latestAlert = fleet.alerts.isNotEmpty ? fleet.alerts.first : null;
      if (latestAlert != null) {
        _addToastNotification(latestAlert);

        final alertColor = _severityColor(latestAlert.priority);
        for (int i = 0; i < 5; i++) {
          _particles.add(_Particle(
            x: _rand.nextDouble(), y: 0.9 + _rand.nextDouble() * 0.1,
            speed: 0.002 + _rand.nextDouble() * 0.003,
            size: 2 + _rand.nextDouble() * 4, opacity: 0.6, color: alertColor,
          ));
        }
      }
      _newAlertCtrl.forward(from: 0);
      if (_listScrollCtrl.hasClients) {
        _listScrollCtrl.animateTo(0,
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeOutCubic);
      }
    }
    _prevAlertCount = newCount;
  }

  void _addToastNotification(AlertModel alert) {
    final toast = _ToastNotification(
      id: alert.id,
      alert: alert,
      timestamp: DateTime.now(),
    );
    setState(() {
      _toastQueue.insert(0, toast);
      if (_toastQueue.length > 5) {
        _toastQueue.removeLast();
      }
    });
    _toastSlideCtrl.forward(from: 0);

    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _toastQueue.isNotEmpty) {
        setState(() => _toastQueue.removeAt(0));
      }
    });
  }

  Color _severityColor(AlertPriority p) => switch (p) {
    AlertPriority.critical => _kRed,
    AlertPriority.high     => _kOrange,
    AlertPriority.medium   => _kAmber,
    AlertPriority.low      => _kGreen,
  };

  @override
  void dispose() {
    _particleCtrl.removeListener(_tickParticles);
    _particleCtrl.dispose(); _scanCtrl.dispose();
    _pulseCtrl.dispose(); _newAlertCtrl.dispose(); _toastSlideCtrl.dispose();
    _tabs.dispose(); _searchCtrl.dispose(); _listScrollCtrl.dispose();
    _toastTimer?.cancel(); _refreshTimer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try { context.read<FleetProvider>().removeListener(_onFleetChanged); }
      catch (_) {}
    });
    super.dispose();
  }

  AlertPriority? _priority(int i) =>
      i == 0 ? null : AlertPriority.values[i - 1];

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;

  void _navigateBack() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => LiveTrackingScreen(
          selectedVehicleId: widget.fromVehicleId,
          vehicles: const [], vehicleId: '',
        ),
      ));
    }
  }

  // ── Open per-vehicle alert settings ──────────────────────────────────────
  void _openVehicleAlertSettings(BuildContext context, AppColorScheme c) {
    final fleet = context.read<FleetProvider>();
    if (fleet.vehicles.isEmpty) {
      _snack('No vehicles found', _kOrange, c);
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.cardMid,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _VehiclePickerSheet(
        vehicles: fleet.vehicles,
        configs:  _vehicleConfigs,
        title:    'Alert Settings',
        subtitle: 'Select a vehicle to configure',
        onVehicleSelected: (vehicle) {
          Navigator.pop(context);
          final cfg = _configFor(vehicle.id, vehicle.type);
          _openAlertConfigSheet(context, c, vehicle, cfg);
        },
      ),
    );
  }

  void _openAlertConfigSheet(BuildContext context, AppColorScheme c,
      dynamic vehicle, VehicleAlertConfig cfg) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.cardMid,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _AlertConfigSheet(
        vehicle: vehicle,
        config:  cfg,
        onSave: (newCfg) async {
          setState(() => _vehicleConfigs[vehicle.id] = newCfg);
          await AlertConfigStore.save(vehicle.id, newCfg);
          if (mounted) _snack('Alert settings saved for ${vehicle.name}', _kGreen, c);
        },
      ),
    );
  }

  // 🆕 v4.0: Open vehicle filter picker
  void _openVehicleFilter(BuildContext context, AppColorScheme c) {
    final fleet = context.read<FleetProvider>();
    if (fleet.vehicles.isEmpty) {
      _snack('No vehicles found', _kOrange, c);
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.cardMid,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _VehiclePickerSheet(
        vehicles: fleet.vehicles,
        configs:  _vehicleConfigs,
        title:    'Filter by Vehicle',
        subtitle: 'Show alerts for a specific vehicle',
        currentSelectedId: _filterVehicleId,
        showAllOption: true,
        onVehicleSelected: (vehicle) {
          Navigator.pop(context);
          setState(() {
            _filterVehicleId = vehicle == null ? null : vehicle.id;
          });
        },
      ),
    );
  }

  // 🆕 v4.0: Navigate to 90-day history viewer
  void _openHistoryViewer() {
    Navigator.push(context, MaterialPageRoute(
      builder: (_) => const _AlertHistoryScreen(),
    ));
  }

  // 🆕 v4.0: Test notification button
  Future<void> _sendTestNotification(BuildContext context, AppColorScheme c) async {
    final fleet = context.read<FleetProvider>();
    final v = fleet.vehicles.isNotEmpty ? fleet.vehicles.first : null;
    final testAlert = AlertModel(
      id:          'test_${DateTime.now().millisecondsSinceEpoch}',
      vehicleId:   v?.id ?? 'test_vehicle',
      vehicleReg:  v?.vehicleReg ?? 'TEST-001',
      vehicleName: v?.name ?? 'Test Vehicle',
      title:       'Test Notification',
      message:     'This is a test alert to verify notifications work.',
      type:        AlertType.ignitionOff,
      priority:    AlertPriority.low,
      timestamp:   DateTime.now(),
      latitude:    v?.lat ?? 28.6139,
      longitude:   v?.lng ?? 77.2090,
      speed:       0,
      vehicleType: _vehicleTypeName(v?.type),
    );
    await NotificationService.showLocalAlertNotification(
      testAlert,
      address: v?.liveAddress ?? 'NEW DELHI, INDIA',
    );
    if (mounted) _snack('Test notification sent! Check your notification tray.', _kBlue, c);
  }

  // 🆕 v4.0: Export alerts to CSV
  Future<void> _exportAlertsToCsv(BuildContext context, AppColorScheme c) async {
    try {
      _snack('Preparing CSV export...', _kBlue, c);

      // Load full 90-day history
      final now = DateTime.now();
      final alerts = await AlertHistoryStore.instance.loadByDateRange(
        from: now.subtract(const Duration(days: 90)),
        to:   now.add(const Duration(days: 1)),
        limit: 10000,
      );

      if (alerts.isEmpty) {
        if (mounted) _snack('No alerts to export', _kOrange, c);
        return;
      }

      // Build CSV
      final rows = <List<dynamic>>[
        [
          'Date',
          'Time',
          'Title',
          'Vehicle Name',
          'Vehicle Reg',
          'Type',
          'Priority',
          'Message',
          'Speed (km/h)',
          'Latitude',
          'Longitude',
          'POC Name',
          'POC Contact',
          'Acknowledged',
        ],
        ...alerts.map((a) => [
          DateFormat('yyyy-MM-dd').format(a.timestamp),
          DateFormat('HH:mm:ss').format(a.timestamp),
          a.title,
          a.vehicleName,
          a.vehicleReg,
          a.type.name,
          a.priority.name,
          a.message,
          a.speed?.toStringAsFixed(1) ?? '',
          a.latitude?.toStringAsFixed(6) ?? '',
          a.longitude?.toStringAsFixed(6) ?? '',
          a.pocName ?? '',
          a.pocContact ?? '',
          a.isAcknowledged ? 'Yes' : 'No',
        ]),
      ];
      final csv = const ListToCsvConverter().convert(rows);

      // Write to file
      final dir = await getTemporaryDirectory();
      final filename = 'nviq_alerts_${DateFormat('yyyyMMdd_HHmmss').format(now)}.csv';
      final file = File('${dir.path}/$filename');
      await file.writeAsString(csv);

      // Share
      await Share.shareXFiles(
        [XFile(file.path)],
        subject: 'NVIQ Alert Report (90 days)',
        text: 'Exported ${alerts.length} alerts from NVIQ Fleet Tracking',
      );

      if (mounted) _snack('Exported ${alerts.length} alerts', _kGreen, c);
    } catch (e) {
      if (mounted) _snack('Export failed: $e', _kRed, c);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // BUILD
  // ══════════════════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: WillPopScope(
        onWillPop: () async { _navigateBack(); return false; },
        child: Scaffold(
          backgroundColor: c.bg,
          appBar: _buildAppBar(c),
          body: Stack(children: [
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _scanCtrl,
                builder: (_, __) => CustomPaint(
                  painter: _ParticlePainter(
                    particles: _particles,
                    scanY: _scanCtrl.value * MediaQuery.of(context).size.height,
                    isDark: _isDark,
                  ),
                ),
              ),
            ),
            AnimatedBuilder(
              animation: _newAlertCtrl,
              builder: (_, __) => Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    color: _kBlue.withOpacity(0.06 * (1 - _newAlertCtrl.value)),
                  ),
                ),
              ),
            ),
            Column(children: [
              if (_searchOpen) _buildSearchBar(c),
              if (_showFilters) _buildFilterBar(c),
              if (_filterVehicleId != null) _buildActiveVehicleFilterBar(c),
              _buildSummaryRow(c),
              Expanded(
                child: TabBarView(
                  controller: _tabs,
                  children: List.generate(
                    _tabLabels.length,
                    (i) => _AlertList(
                      priority:        _priority(i),
                      searchQuery:     _searchQuery,
                      vehicleFilterId: _filterVehicleId,
                      pulseCtrl:       _pulseCtrl,
                      scrollCtrl:      i == 0 ? _listScrollCtrl : null,
                      severityColor:   _severityColor,
                      vehicleConfigs:  _vehicleConfigs,
                    ),
                  ),
                ),
              ),
            ]),
            _buildToastStack(c),
          ]),
        ),
      ),
    );
  }

  Widget _buildToastStack(AppColorScheme c) {
    return Positioned(
      top: MediaQuery.of(context).padding.top + 8,
      left: 8,
      right: 8,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(
          _toastQueue.length,
          (i) => _RealTimeToastCard(
            toast: _toastQueue[i],
            color: _severityColor(_toastQueue[i].alert.priority),
            animationController: _toastSlideCtrl,
            index: i,
            onDismiss: () {
              setState(() => _toastQueue.removeAt(i));
            },
          ).animate()
              .slideY(begin: -0.3 * (i + 1), end: 0, duration: 300.ms, curve: Curves.easeOutCubic)
              .fadeIn(duration: 250.ms),
        ),
      ),
    );
  }

  // ── AppBar ─────────────────────────────────────────────────────────────────
  PreferredSizeWidget _buildAppBar(AppColorScheme c) {
    return AppBar(
      backgroundColor: c.card,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      leading: IconButton(
        icon: Icon(Icons.arrow_back_ios_new_rounded, color: c.textSub, size: 18),
        onPressed: _navigateBack,
        tooltip: 'Back to Tracking',
      ),
      title: Consumer<FleetProvider>(builder: (_, fleet, __) {
        return Column(children: [
          Text('Alerts', style: GoogleFonts.rajdhani(
              color: c.textPrimary, fontWeight: FontWeight.w700,
              fontSize: 20, letterSpacing: 0.5)),
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (fleet.unreadAlertCount > 0) ...[
              AnimatedBuilder(
                animation: _pulseCtrl,
                builder: (_, __) => Container(
                  width: 6, height: 6,
                  decoration: BoxDecoration(
                    color: _kRed.withOpacity(0.5 + 0.5 * _pulseCtrl.value),
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(
                        color: _kRed.withOpacity(0.4 * _pulseCtrl.value),
                        blurRadius: 6)],
                  ),
                ),
              ),
              const SizedBox(width: 4),
            ],
            Text(
              fleet.unreadAlertCount > 0
                  ? '${fleet.unreadAlertCount} unread' : 'All read',
              style: GoogleFonts.rajdhani(
                  color: fleet.unreadAlertCount > 0 ? _kRed : c.textMuted,
                  fontSize: 11),
            ),
            const SizedBox(width: 8),
            AnimatedBuilder(
              animation: _pulseCtrl,
              builder: (_, __) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: _kGreen.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                      color: _kGreen.withOpacity(0.30 + 0.20 * _pulseCtrl.value)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(
                    width: 4, height: 4,
                    decoration: BoxDecoration(
                      color: _kGreen.withOpacity(0.5 + 0.5 * _pulseCtrl.value),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text('LIVE', style: GoogleFonts.rajdhani(
                      color: _kGreen, fontSize: 8,
                      fontWeight: FontWeight.w800, letterSpacing: 0.8)),
                ]),
              ),
            ),
          ]),
        ]);
      }),
      centerTitle: true,
      actions: [
        // 🆕 v4.0: History viewer
        IconButton(
          icon: Icon(Icons.history_rounded, color: c.textMuted, size: 20),
          tooltip: 'View 90-day history',
          onPressed: _openHistoryViewer,
        ),
        // Filter by vehicle
        IconButton(
          icon: Stack(clipBehavior: Clip.none, children: [
            Icon(Icons.directions_car_rounded,
                color: _filterVehicleId != null ? _kBlue : c.textMuted, size: 20),
            if (_filterVehicleId != null)
              Positioned(
                right: -2, top: -2,
                child: Container(
                  width: 8, height: 8,
                  decoration: BoxDecoration(
                    color: _kBlue,
                    shape: BoxShape.circle,
                    border: Border.all(color: c.card, width: 1.5),
                  ),
                ),
              ),
          ]),
          tooltip: 'Filter by vehicle',
          onPressed: () => _openVehicleFilter(context, c),
        ),
        // Alert configuration button
        IconButton(
          icon: Icon(Icons.tune_rounded, color: c.textMuted, size: 20),
          tooltip: 'Alert Settings per Vehicle',
          onPressed: () => _openVehicleAlertSettings(context, c),
        ),
        IconButton(
          icon: Icon(_showFilters
              ? Icons.filter_alt_off_rounded : Icons.filter_alt_rounded,
              color: c.textMuted, size: 20),
          onPressed: () => setState(() => _showFilters = !_showFilters),
        ),
        IconButton(
          icon: Icon(_searchOpen
              ? Icons.search_off_rounded : Icons.search_rounded,
              color: c.textMuted, size: 20),
          onPressed: () {
            setState(() {
              _searchOpen = !_searchOpen;
              if (!_searchOpen) {
                _searchQuery = '';
                _searchCtrl.clear();
                context.read<FleetProvider>().setSearchQuery('');
              }
            });
          },
        ),
        Consumer<FleetProvider>(builder: (_, fleet, __) {
          return Stack(clipBehavior: Clip.none, children: [
            PopupMenuButton<String>(
              icon: Icon(Icons.more_vert_rounded, color: c.textMuted, size: 20),
              color: c.cardMid,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              onSelected: (v) async {
                switch (v) {
                  case 'read_all':
                    fleet.markAllAlertsRead();
                    if (mounted) _snack('All alerts marked as read', _kGreen, c);
                  case 'ack_all':
                    await fleet.acknowledgeAllAlerts();
                    if (mounted) _snack('All alerts acknowledged', _kGreen, c);
                  case 'clear_all':
                    final ok = await _confirmDialog(
                        c, 'Clear all alerts?',
                        'This will permanently remove all alerts from memory and database.');
                    if (ok == true && mounted) {
                      fleet.clearAllAlerts();
                      _snack('All alerts cleared', _kOrange, c);
                    }
                  case 'refresh':
                    await fleet.refreshAlerts(showLoading: true);
                    if (mounted) _snack('Alerts refreshed', _kBlue, c);
                  case 'alert_settings':
                    _openVehicleAlertSettings(context, c);
                  case 'view_history':
                    _openHistoryViewer();
                  case 'export_csv':
                    _exportAlertsToCsv(context, c);
                  case 'test_notification':
                    _sendTestNotification(context, c);
                  case 'back_to_tracking':
                    _navigateBack();
                }
              },
              itemBuilder: (_) => [
                _menuItem(c, 'refresh',          Icons.refresh_rounded,      'Refresh'),
                _menuItem(c, 'read_all',          Icons.done_all_rounded,     'Mark all read'),
                _menuItem(c, 'ack_all',           Icons.check_circle_rounded, 'Acknowledge all'),
                const PopupMenuDivider(),
                _menuItem(c, 'view_history',      Icons.history_rounded,      'Full History (90 days)',
                    color: _kPurple),
                _menuItem(c, 'export_csv',        Icons.download_rounded,     'Export to CSV',
                    color: _kGreen),
                _menuItem(c, 'test_notification', Icons.notifications_active_rounded,
                    'Test Notification', color: _kBlue),
                const PopupMenuDivider(),
                _menuItem(c, 'alert_settings',    Icons.tune_rounded,         'Alert Settings',
                    color: _kBlue),
                _menuItem(c, 'back_to_tracking',  Icons.map_rounded,          'Back to Tracking',
                    color: _kBlue),
                const PopupMenuDivider(),
                _menuItem(c, 'clear_all',         Icons.delete_sweep_rounded, 'Clear all',
                    color: _kRed),
              ],
            ),
            if (fleet.unreadAlertCount > 0)
              Positioned(
                top: 8, right: 8,
                child: AnimatedBuilder(
                  animation: _pulseCtrl,
                  builder: (_, __) => Container(
                    width: 8, height: 8,
                    decoration: BoxDecoration(
                      color: _kRed, shape: BoxShape.circle,
                      border: Border.all(color: c.card, width: 1.5),
                      boxShadow: [BoxShadow(
                          color: _kRed.withOpacity(0.5 * _pulseCtrl.value),
                          blurRadius: 8)],
                    ),
                  ),
                ),
              ),
          ]);
        }),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(49),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            height: 1,
            decoration: BoxDecoration(gradient: LinearGradient(colors: [
              Colors.transparent, c.accent.withOpacity(0.30), Colors.transparent,
            ])),
          ),
          TabBar(
            controller: _tabs, isScrollable: true,
            labelColor: _kBlue, unselectedLabelColor: c.textMuted,
            indicatorColor: _kBlue, indicatorWeight: 2,
            labelStyle: GoogleFonts.rajdhani(
                fontWeight: FontWeight.w700, fontSize: 13, letterSpacing: 0.5),
            unselectedLabelStyle: GoogleFonts.rajdhani(fontSize: 13),
            tabs: _tabLabels.map((l) => Tab(text: l)).toList(),
          ),
        ]),
      ),
    );
  }

  // ── Search bar ─────────────────────────────────────────────────────────────
  Widget _buildSearchBar(AppColorScheme c) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: c.cardMid, borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border),
      ),
      child: TextField(
        controller: _searchCtrl, autofocus: true,
        style: GoogleFonts.rajdhani(color: c.textPrimary, fontSize: 14),
        decoration: InputDecoration(
          hintText: 'Search by title, message, vehicle, driver…',
          hintStyle: GoogleFonts.rajdhani(color: c.textMuted),
          border: InputBorder.none,
          icon: Icon(Icons.search_rounded, color: c.textMuted, size: 18),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: Icon(Icons.clear_rounded, color: c.textMuted),
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() => _searchQuery = '');
                    context.read<FleetProvider>().setSearchQuery('');
                  })
              : null,
        ),
        onChanged: (v) {
          setState(() => _searchQuery = v.toLowerCase());
          context.read<FleetProvider>().setSearchQuery(v);
        },
      ),
    ).animate().fadeIn(duration: 200.ms).slideY(begin: -0.1, end: 0, duration: 200.ms);
  }

  // 🆕 v4.0: Show active vehicle filter chip
  Widget _buildActiveVehicleFilterBar(AppColorScheme c) {
    final fleet   = context.read<FleetProvider>();
    final vehicle = fleet.vehicles.cast<dynamic>().firstWhere(
        (v) => v.id == _filterVehicleId,
        orElse: () => null);
    if (vehicle == null) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: _kBlue.withOpacity(0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _kBlue.withOpacity(0.30)),
      ),
      child: Row(children: [
        const Icon(Icons.directions_car_rounded, color: _kBlue, size: 14),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Filtering: ${vehicle.name} (${vehicle.vehicleReg ?? "N/A"})',
            style: GoogleFonts.rajdhani(
                color: _kBlue, fontSize: 12, fontWeight: FontWeight.w700),
            maxLines: 1, overflow: TextOverflow.ellipsis,
          ),
        ),
        GestureDetector(
          onTap: () => setState(() => _filterVehicleId = null),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: _kBlue.withOpacity(0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Icon(Icons.close_rounded, color: _kBlue, size: 12),
          ),
        ),
      ]),
    ).animate().fadeIn(duration: 200.ms);
  }

  // ── Filter bar ─────────────────────────────────────────────────────────────
  Widget _buildFilterBar(AppColorScheme c) {
    return Consumer<FleetProvider>(builder: (_, fleet, __) {
      return Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: c.cardMid, borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Filter by severity',
                style: GoogleFonts.rajdhani(
                    color: c.textSub, fontSize: 11,
                    fontWeight: FontWeight.w700, letterSpacing: 0.5)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              _filterChip(c, 'All',      null,                   fleet),
              _filterChip(c, 'Critical', AlertPriority.critical, fleet),
              _filterChip(c, 'High',     AlertPriority.high,     fleet),
              _filterChip(c, 'Medium',   AlertPriority.medium,   fleet),
              _filterChip(c, 'Low',      AlertPriority.low,      fleet),
            ]),
            if (fleet.hasActiveFilters || _filterVehicleId != null) ...[
              const SizedBox(height: 8),
              GestureDetector(
                onTap: () {
                  fleet.clearFilters();
                  setState(() {
                    _searchQuery = '';
                    _searchCtrl.clear();
                    _filterVehicleId = null;
                  });
                },
                child: Text('Clear all filters',
                    style: GoogleFonts.rajdhani(
                        color: _kBlue, fontSize: 10, fontWeight: FontWeight.w600)),
              ),
            ],
          ],
        ),
      ).animate().fadeIn(duration: 200.ms);
    });
  }

  Widget _filterChip(AppColorScheme c, String label,
      AlertPriority? priority, FleetProvider fleet) {
    final isActive = priority == fleet.filterState.priority;
    final color    = priority != null ? _severityColor(priority) : _kBlue;
    return GestureDetector(
      onTap: () => fleet.setPriorityFilter(isActive ? null : priority),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isActive ? color.withOpacity(0.15) : c.border.withOpacity(0.4),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: isActive ? color.withOpacity(0.45) : c.border),
        ),
        child: Text(label, style: GoogleFonts.rajdhani(
            color: isActive ? color : c.textMuted,
            fontSize: 11, fontWeight: FontWeight.w600)),
      ),
    );
  }

  // ── Summary row ────────────────────────────────────────────────────────────
  Widget _buildSummaryRow(AppColorScheme c) {
    return Consumer<FleetProvider>(builder: (_, fleet, __) {
      final counts = fleet.alertCountsByPriority;
      return Container(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: c.card, borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.border),
        ),
        child: Row(children: [
          _summaryChip(c, fleet, counts[AlertPriority.critical] ?? 0, 'Critical', _kRed),
          const SizedBox(width: 8),
          _summaryChip(c, fleet, counts[AlertPriority.high]     ?? 0, 'High',     _kOrange),
          const SizedBox(width: 8),
          _summaryChip(c, fleet, counts[AlertPriority.medium]   ?? 0, 'Medium',   _kAmber),
          const SizedBox(width: 8),
          _summaryChip(c, fleet, counts[AlertPriority.low]      ?? 0, 'Low',      _kGreen),
          const Spacer(),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${fleet.totalAlertCount} total',
                style: GoogleFonts.rajdhani(
                    color: c.textMuted, fontSize: 10, fontWeight: FontWeight.w600)),
            if (fleet.unreadAlertCount > 0)
              AnimatedBuilder(
                animation: _pulseCtrl,
                builder: (_, __) => Text('${fleet.unreadAlertCount} unread',
                    style: GoogleFonts.rajdhani(
                        color: _kRed.withOpacity(0.6 + 0.4 * _pulseCtrl.value),
                        fontSize: 9)),
              ),
          ]),
        ]),
      );
    });
  }

  Widget _summaryChip(AppColorScheme c, FleetProvider fleet,
      int count, String label, Color color) {
    return GestureDetector(
      onTap: () {
        final p = label == 'Critical' ? AlertPriority.critical
            : label == 'High' ? AlertPriority.high
            : label == 'Medium' ? AlertPriority.medium : AlertPriority.low;
        _tabs.animateTo(AlertPriority.values.indexOf(p) + 1);
      },
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: color.withOpacity(count > 0 ? 0.15 : 0.06),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: color.withOpacity(count > 0 ? 0.35 : 0.12)),
          ),
          child: Text('$count', style: GoogleFonts.rajdhani(
              color: color.withOpacity(count > 0 ? 1.0 : 0.4),
              fontSize: 11, fontWeight: FontWeight.w900)),
        ),
        const SizedBox(width: 4),
        Text(label, style: GoogleFonts.rajdhani(color: c.textMuted, fontSize: 10)),
      ]),
    );
  }

  // ── Helpers ────────────────────────────────────────────────────────────────
  PopupMenuItem<String> _menuItem(AppColorScheme c, String value,
      IconData icon, String label, {Color? color}) =>
      PopupMenuItem(
        value: value,
        child: Row(children: [
          Icon(icon, color: color ?? c.textSub, size: 17),
          const SizedBox(width: 10),
          Text(label, style: GoogleFonts.rajdhani(
              color: color ?? c.textSub, fontSize: 13)),
        ]),
      );

  Future<bool?> _confirmDialog(AppColorScheme c, String title, String body) =>
      showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          backgroundColor: c.cardMid,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text(title, style: GoogleFonts.rajdhani(
              color: c.textPrimary, fontWeight: FontWeight.w700)),
          content: Text(body, style: GoogleFonts.rajdhani(
              color: c.textSub, height: 1.5)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('Cancel', style: GoogleFonts.rajdhani(color: c.textMuted)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text('Confirm', style: GoogleFonts.rajdhani(color: _kRed)),
            ),
          ],
        ),
      );

  void _snack(String msg, Color color, AppColorScheme c) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg, style: GoogleFonts.rajdhani(color: Colors.white)),
      behavior: SnackBarBehavior.floating,
      backgroundColor: color.withOpacity(0.88),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      margin: const EdgeInsets.all(12),
      duration: const Duration(seconds: 2),
    ));
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// REAL-TIME TOAST NOTIFICATION CARD
// ─────────────────────────────────────────────────────────────────────────────
class _RealTimeToastCard extends StatefulWidget {
  final _ToastNotification toast;
  final Color color;
  final AnimationController animationController;
  final int index;
  final VoidCallback onDismiss;

  const _RealTimeToastCard({
    required this.toast,
    required this.color,
    required this.animationController,
    required this.index,
    required this.onDismiss,
  });

  @override
  State<_RealTimeToastCard> createState() => _RealTimeToastCardState();
}

class _RealTimeToastCardState extends State<_RealTimeToastCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _expandCtrl;

  @override
  void initState() {
    super.initState();
    _expandCtrl = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 300))..forward();
  }

  @override
  void dispose() {
    _expandCtrl.dispose();
    super.dispose();
  }

  String _formatTimestamp(DateTime dt) {
    return DateFormat('HH:mm:ss').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final alert = widget.toast.alert;
    final color = widget.color;

    return AnimatedBuilder(
      animation: _expandCtrl,
      builder: (_, __) => GestureDetector(
        onHorizontalDragEnd: (details) {
          if (details.primaryVelocity! > 300) {
            _expandCtrl.reverse().then((_) => widget.onDismiss());
          }
        },
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          constraints: BoxConstraints(
            maxHeight: 120 * _expandCtrl.value,
          ),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withOpacity(0.35), width: 1.5),
            boxShadow: [
              BoxShadow(
                color: color.withOpacity(0.15),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: 3,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [color.withOpacity(0.3), color],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: color.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: color.withOpacity(0.25)),
                        ),
                        child: Icon(alert.theme.icon, color: color, size: 16),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    alert.title,
                                    style: GoogleFonts.rajdhani(
                                      color: c.textPrimary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: color.withOpacity(0.12),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: color.withOpacity(0.25),
                                    ),
                                  ),
                                  child: Text(
                                    _formatTimestamp(widget.toast.timestamp),
                                    style: GoogleFonts.rajdhani(
                                      color: color,
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              alert.displayVehicle.isNotEmpty
                                  ? '${alert.displayVehicle} (${alert.vehicleReg})'
                                  : alert.vehicleReg,
                              style: GoogleFonts.rajdhani(
                                color: c.textSub,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              alert.message,
                              style: GoogleFonts.rajdhani(
                                color: c.textMuted,
                                fontSize: 10,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: widget.onDismiss,
                        child: Icon(
                          Icons.close_rounded,
                          color: c.textMuted,
                          size: 16,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// VEHICLE PICKER SHEET — choose vehicle for configure / filter / etc.
// ─────────────────────────────────────────────────────────────────────────────
class _VehiclePickerSheet extends StatelessWidget {
  final List<dynamic>                   vehicles;
  final Map<String, VehicleAlertConfig> configs;
  final String                          title;
  final String                          subtitle;
  final String?                         currentSelectedId;
  final bool                            showAllOption;
  final void Function(dynamic)          onVehicleSelected;

  const _VehiclePickerSheet({
    required this.vehicles,
    required this.configs,
    required this.title,
    required this.subtitle,
    required this.onVehicleSelected,
    this.currentSelectedId,
    this.showAllOption = false,
  });

  static String _safeTypeName(dynamic vehicleType) {
    if (vehicleType == null) return 'car';
    try { return (vehicleType as dynamic).name as String? ?? vehicleType.toString(); }
    catch (_) { return vehicleType.toString(); }
  }

  static IconData _iconForType(String type) {
    final t = type.toLowerCase();
    if (t.contains('bike') || t.contains('motorcycle')) return Icons.two_wheeler_rounded;
    if (t.contains('truck') || t.contains('lorry'))     return Icons.local_shipping_rounded;
    if (t.contains('tractor'))                           return Icons.agriculture_rounded;
    if (t.contains('bus'))                               return Icons.directions_bus_rounded;
    return Icons.directions_car_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.92,
      builder: (_, scrollCtrl) => Column(children: [
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 8),
          child: Center(
            child: Container(
              width: 36, height: 4,
              decoration: BoxDecoration(
                  color: c.border, borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: _kBlue.withOpacity(0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _kBlue.withOpacity(0.25)),
              ),
              child: const Icon(Icons.tune_rounded, color: _kBlue, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: GoogleFonts.rajdhani(
                    color: c.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
                Text(subtitle, style: GoogleFonts.rajdhani(
                    color: c.textMuted, fontSize: 11)),
              ]),
            ),
          ]),
        ),
        Container(height: 1, color: c.border),
        Expanded(
          child: ListView.builder(
            controller: scrollCtrl,
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: vehicles.length + (showAllOption ? 1 : 0),
            itemBuilder: (_, i) {
              // 🆕 v4.0: "All vehicles" option
              if (showAllOption && i == 0) {
                final isSelected = currentSelectedId == null;
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 20, vertical: 6),
                  leading: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: _kGreen.withOpacity(0.10),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: isSelected
                              ? _kGreen.withOpacity(0.60)
                              : _kGreen.withOpacity(0.20)),
                    ),
                    child: const Icon(Icons.select_all_rounded,
                        color: _kGreen, size: 20),
                  ),
                  title: Text(
                    'All Vehicles',
                    style: GoogleFonts.rajdhani(
                        color: c.textPrimary, fontSize: 14,
                        fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'Show alerts for every vehicle',
                    style: GoogleFonts.rajdhani(
                        color: c.textMuted, fontSize: 11),
                  ),
                  trailing: isSelected
                      ? const Icon(Icons.check_circle_rounded,
                          color: _kGreen, size: 20)
                      : Icon(Icons.chevron_right_rounded,
                          color: c.textMuted, size: 20),
                  onTap: () => onVehicleSelected(null),
                );
              }
              final v = vehicles[showAllOption ? i - 1 : i];
              final cfg    = configs[v.id];
              final hasCustom = cfg != null;
              final isSelected = currentSelectedId == v.id;
              return ListTile(
                contentPadding: const EdgeInsets.symmetric(
                    horizontal: 20, vertical: 6),
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _kBlue.withOpacity(0.10),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: isSelected
                            ? _kBlue.withOpacity(0.60)
                            : _kBlue.withOpacity(0.20)),
                  ),
                  child: Icon(
                    _iconForType(_safeTypeName(v.type)),
                    color: _kBlue, size: 20,
                  ),
                ),
                title: Text(
                  v.name,
                  style: GoogleFonts.rajdhani(
                      color: c.textPrimary, fontSize: 14,
                      fontWeight: FontWeight.w700),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${v.vehicleReg ?? "N/A"} · ${_safeTypeName(v.type)}',
                      style: GoogleFonts.rajdhani(
                          color: c.textMuted, fontSize: 11),
                    ),
                    if (hasCustom)
                      Container(
                        margin: const EdgeInsets.only(top: 3),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: _kGreen.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                              color: _kGreen.withOpacity(0.30)),
                        ),
                        child: Text(
                          'Custom config · ${cfg!.overspeedKmh.toStringAsFixed(0)} km/h limit',
                          style: GoogleFonts.rajdhani(
                              color: _kGreen, fontSize: 9,
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                  ],
                ),
                trailing: isSelected
                    ? const Icon(Icons.check_circle_rounded,
                        color: _kBlue, size: 20)
                    : Icon(Icons.chevron_right_rounded,
                        color: c.textMuted, size: 20),
                onTap: () => onVehicleSelected(v),
              );
            },
          ),
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// ALERT CONFIG SHEET — full per-vehicle alert configuration UI
// ─────────────────────────────────────────────────────────────────────────────
class _AlertConfigSheet extends StatefulWidget {
  final dynamic              vehicle;
  final VehicleAlertConfig   config;
  final void Function(VehicleAlertConfig) onSave;

  const _AlertConfigSheet({
    required this.vehicle,
    required this.config,
    required this.onSave,
  });

  @override
  State<_AlertConfigSheet> createState() => _AlertConfigSheetState();
}

class _AlertConfigSheetState extends State<_AlertConfigSheet> {
  late VehicleAlertConfig _cfg;

  @override
  void initState() {
    super.initState();
    _cfg = widget.config;
  }

  String get _vehicleType {
    final t = widget.vehicle.type;
    if (t == null) return 'car';
    try { return (t as dynamic).name as String? ?? t.toString(); }
    catch (_) { return t.toString(); }
  }

  double get _maxSpeed {
    final t = _vehicleType.toLowerCase();
    if (t.contains('bike'))    return 150.0;
    if (t.contains('truck'))   return 120.0;
    if (t.contains('tractor')) return 60.0;
    return 200.0;
  }

  void _resetToDefaults() {
    setState(() {
      _cfg = VehicleAlertConfig.defaultsFor(_vehicleType);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      maxChildSize: 0.97,
      builder: (_, scrollCtrl) => Column(children: [
        Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Column(children: [
            Center(
              child: Container(
                width: 36, height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                    color: c.border, borderRadius: BorderRadius.circular(10)),
              ),
            ),
            Row(children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _kPurple.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _kPurple.withOpacity(0.25)),
                ),
                child: const Icon(Icons.settings_rounded,
                    color: _kPurple, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.vehicle.name,
                        style: GoogleFonts.rajdhani(
                            color: c.textPrimary, fontSize: 16,
                            fontWeight: FontWeight.w700)),
                    Text('${widget.vehicle.vehicleReg ?? "N/A"} · $_vehicleType',
                        style: GoogleFonts.rajdhani(
                            color: c.textMuted, fontSize: 11)),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: _resetToDefaults,
                icon: const Icon(Icons.restart_alt_rounded, size: 14),
                label: Text('Reset', style: GoogleFonts.rajdhani(fontSize: 12)),
                style: TextButton.styleFrom(
                  foregroundColor: _kOrange,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
              ),
            ]),
            const SizedBox(height: 12),
          ]),
        ),
        Container(height: 1, color: c.border),
        Expanded(
          child: SingleChildScrollView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionHeader(c, Icons.speed_rounded, 'Speed Alerts', _kRed),
                _toggleRow(c, 'Overspeed Alert', _cfg.enableOverspeed, _kOrange,
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(enableOverspeed: v))),
                if (_cfg.enableOverspeed) ...[
                  _sliderRow(
                    c, 'Speed Limit',
                    value: _cfg.overspeedKmh,
                    min: 20, max: _maxSpeed,
                    unit: 'km/h', color: _kOrange,
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(
                          overspeedKmh: v,
                          extremeOverspeedKmh: v >= _cfg.extremeOverspeedKmh
                              ? v + 20 : _cfg.extremeOverspeedKmh,
                        )),
                  ),
                ],
                const SizedBox(height: 8),
                _toggleRow(c, 'Extreme Overspeed Alert',
                    _cfg.enableExtremeOverspeed, _kRed,
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(enableExtremeOverspeed: v))),
                if (_cfg.enableExtremeOverspeed) ...[
                  _sliderRow(
                    c, 'Extreme Speed Limit',
                    value: _cfg.extremeOverspeedKmh,
                    min: _cfg.overspeedKmh + 5, max: _maxSpeed,
                    unit: 'km/h', color: _kRed,
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(extremeOverspeedKmh: v)),
                  ),
                ],

                const SizedBox(height: 20),
                _sectionHeader(c, Icons.warning_amber_rounded,
                    'Driving Behaviour', _kAmber),
                _toggleRow(c, 'Harsh Braking Alert',
                    _cfg.enableHarshBraking, _kRed,
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(enableHarshBraking: v))),
                if (_cfg.enableHarshBraking) ...[
                  _sliderRow(
                    c, 'Braking Sensitivity (speed drop)',
                    value: _cfg.harshBrakingDelta,
                    min: 5, max: 50,
                    unit: 'km/h', color: _kRed,
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(harshBrakingDelta: v)),
                  ),
                ],
                const SizedBox(height: 8),
                _toggleRow(c, 'Harsh Acceleration Alert',
                    _cfg.enableHarshAcceleration, _kOrange,
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(enableHarshAcceleration: v))),
                if (_cfg.enableHarshAcceleration) ...[
                  _sliderRow(
                    c, 'Acceleration Sensitivity (speed gain)',
                    value: _cfg.harshAccelDelta,
                    min: 5, max: 50,
                    unit: 'km/h', color: _kOrange,
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(harshAccelDelta: v)),
                  ),
                ],

                const SizedBox(height: 20),
                _sectionHeader(c, Icons.local_gas_station_rounded,
                    'Engine & Idling', _kAmber),
                _toggleRow(c, 'Extended Idling Alert',
                    _cfg.enableIdling, _kAmber,
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(enableIdling: v))),
                if (_cfg.enableIdling) ...[
                  _sliderRow(
                    c, 'Idle Threshold',
                    value: _cfg.idleMinutes,
                    min: 1, max: 30,
                    unit: 'min', color: _kAmber,
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(idleMinutes: v)),
                  ),
                ],
                const SizedBox(height: 8),
                _toggleRow(c, 'Ignition ON/OFF Alerts',
                    _cfg.enableIgnitionOnOff, _kGreen,
                    subtitle: 'Triggered by backend device events',
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(enableIgnitionOnOff: v))),

                const SizedBox(height: 20),
                _sectionHeader(c, Icons.security_rounded, 'Security', _kRed),
                _toggleRow(c, 'Power Cut Alert', _cfg.enablePowerCut, _kRed,
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(enablePowerCut: v))),
                const SizedBox(height: 8),
                _toggleRow(c, 'Unauthorized Movement',
                    _cfg.enableUnauthorizedMovement, _kRed,
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(enableUnauthorizedMovement: v))),
                const SizedBox(height: 8),
                _toggleRow(c, 'Parking Alert', _cfg.enableParking, _kBlue,
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(enableParking: v))),

                const SizedBox(height: 20),
                _sectionHeader(c, Icons.location_on_rounded, 'Geofence', _kPurple),
                _toggleRow(c, 'Geofence Entry/Exit Alerts',
                    _cfg.enableGeofence, _kPurple,
                    subtitle: 'Fires when vehicle crosses a geofence boundary',
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(enableGeofence: v))),

                const SizedBox(height: 20),
                _sectionHeader(c, Icons.health_and_safety_rounded,
                    'Vehicle Health', _kGreen),
                _toggleRow(c, 'Low Fuel Alert', _cfg.enableLowFuel, _kOrange,
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(enableLowFuel: v))),
                if (_cfg.enableLowFuel) ...[
                  _sliderRow(
                    c, 'Fuel Warning Threshold',
                    value: _cfg.lowFuelPercent,
                    min: 5, max: 40,
                    unit: '%', color: _kOrange,
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(lowFuelPercent: v)),
                  ),
                ],
                const SizedBox(height: 8),
                _toggleRow(c, 'Low Battery Alert',
                    _cfg.enableLowBattery, _kBlue,
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(enableLowBattery: v))),
                if (_cfg.enableLowBattery) ...[
                  _sliderRow(
                    c, 'Battery Voltage Threshold',
                    value: _cfg.lowBatteryVoltage,
                    min: 9.0, max: 13.5,
                    unit: 'V', color: _kBlue, divisions: 45,
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(lowBatteryVoltage: v)),
                  ),
                ],
                const SizedBox(height: 8),
                _toggleRow(c, 'GPS Signal Lost Alert',
                    _cfg.enableGpsLost, _kPurple,
                    onChanged: (v) => setState(() =>
                        _cfg = _cfg.copyWith(enableGpsLost: v))),

                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      widget.onSave(_cfg);
                      Navigator.pop(context);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _kBlue,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                      elevation: 0,
                    ),
                    icon: const Icon(Icons.save_rounded, size: 18),
                    label: Text('Save Alert Configuration',
                        style: GoogleFonts.rajdhani(
                            fontSize: 14, fontWeight: FontWeight.w700,
                            letterSpacing: 0.3)),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ]),
    );
  }

  Widget _sectionHeader(AppColorScheme c, IconData icon, String label, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: color.withOpacity(0.12),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: color.withOpacity(0.25)),
          ),
          child: Icon(icon, color: color, size: 14),
        ),
        const SizedBox(width: 8),
        Text(label, style: GoogleFonts.rajdhani(
            color: color, fontSize: 13,
            fontWeight: FontWeight.w800, letterSpacing: 0.5)),
        const SizedBox(width: 8),
        Expanded(child: Container(height: 1, color: color.withOpacity(0.15))),
      ]),
    );
  }

  Widget _toggleRow(AppColorScheme c, String label, bool value, Color color,
      {String? subtitle, required void Function(bool) onChanged}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: value ? color.withOpacity(0.06) : c.card.withOpacity(0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: value ? color.withOpacity(0.25) : c.border.withOpacity(0.5)),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: GoogleFonts.rajdhani(
                color: value ? c.textPrimary : c.textMuted,
                fontSize: 13, fontWeight: FontWeight.w600)),
            if (subtitle != null)
              Text(subtitle, style: GoogleFonts.rajdhani(
                  color: c.textMuted, fontSize: 10)),
          ]),
        ),
        Switch(
          value: value, onChanged: onChanged,
          activeColor: color,
          activeTrackColor: color.withOpacity(0.25),
          inactiveThumbColor: c.textMuted,
          inactiveTrackColor: c.border,
        ),
      ]),
    );
  }

  Widget _sliderRow(AppColorScheme c, String label,
      {required double value, required double min, required double max,
       required String unit, required Color color,
       int? divisions, required void Function(double) onChanged}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6, left: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.15)),
      ),
      child: Column(children: [
        Row(children: [
          Text(label, style: GoogleFonts.rajdhani(
              color: c.textSub, fontSize: 11)),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: color.withOpacity(0.15),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: color.withOpacity(0.30)),
            ),
            child: Text(
              '${value.toStringAsFixed(unit == 'V' ? 1 : 0)} $unit',
              style: GoogleFonts.rajdhani(
                  color: color, fontSize: 12, fontWeight: FontWeight.w800),
            ),
          ),
        ]),
        SliderTheme(
          data: SliderThemeData(
            trackHeight: 3,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
            activeTrackColor: color,
            inactiveTrackColor: color.withOpacity(0.15),
            thumbColor: color,
            overlayColor: color.withOpacity(0.15),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min, max: max,
            divisions: divisions ?? max.toInt() - min.toInt(),
            onChanged: onChanged,
          ),
        ),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('${min.toStringAsFixed(unit == 'V' ? 1 : 0)}$unit',
              style: GoogleFonts.rajdhani(color: c.textMuted, fontSize: 9)),
          Text('${max.toStringAsFixed(unit == 'V' ? 1 : 0)}$unit',
              style: GoogleFonts.rajdhani(color: c.textMuted, fontSize: 9)),
        ]),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// ALERT LIST — per tab, live Consumer rebuild
// ─────────────────────────────────────────────────────────────────────────────
class _AlertList extends StatelessWidget {
  final AlertPriority?                          priority;
  final String                                  searchQuery;
  final String?                                 vehicleFilterId; // 🆕 v4.0
  final AnimationController                     pulseCtrl;
  final ScrollController?                       scrollCtrl;
  final Color Function(AlertPriority)           severityColor;
  final Map<String, VehicleAlertConfig>         vehicleConfigs;

  const _AlertList({
    required this.priority,
    required this.searchQuery,
    required this.pulseCtrl,
    required this.severityColor,
    required this.vehicleConfigs,
    this.vehicleFilterId,
    this.scrollCtrl,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Consumer<FleetProvider>(builder: (_, fleet, __) {
      if (fleet.alertsLoading) {
        return const Center(child: CircularProgressIndicator(color: _kBlue));
      }
      var alerts = fleet.alertsByPriority(priority);

      // 🆕 v4.0: Filter by selected vehicle
      if (vehicleFilterId != null) {
        alerts = alerts.where((a) => a.vehicleId == vehicleFilterId).toList();
      }

      if (searchQuery.isNotEmpty) {
        final q = searchQuery.toLowerCase();
        alerts = alerts.where((a) =>
            a.title.toLowerCase().contains(q)          ||
            a.message.toLowerCase().contains(q)        ||
            a.vehicleReg.toLowerCase().contains(q)     ||
            a.displayVehicle.toLowerCase().contains(q) ||
            (a.pocName?.toLowerCase().contains(q) ?? false)).toList();
      }
      if (alerts.isEmpty) return _buildEmpty(c, priority, searchQuery);
      return RefreshIndicator(
        color: _kBlue, backgroundColor: c.card,
        onRefresh: () => fleet.refreshAlerts(showLoading: false),
        child: ListView.builder(
          controller: scrollCtrl,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 100),
          itemCount: alerts.length,
          itemBuilder: (_, i) => _AlertCard(
            key: ValueKey(alerts[i].id),
            alert: alerts[i],
            pulseCtrl: pulseCtrl,
            severityColor: severityColor,
            vehicleConfig: vehicleConfigs[alerts[i].vehicleId],
          )
              .animate()
              .fadeIn(delay: (i * 25).ms, duration: 300.ms)
              .slideY(begin: 0.05, end: 0, duration: 280.ms),
        ),
      );
    });
  }

  Widget _buildEmpty(AppColorScheme c, AlertPriority? p, String q) {
    return Center(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
              color: c.border.withOpacity(0.4), shape: BoxShape.circle),
          child: Icon(
            q.isNotEmpty ? Icons.search_off_rounded : Icons.notifications_off_rounded,
            color: c.textMuted, size: 48,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          q.isNotEmpty ? 'No results for "$q"'
              : p != null ? 'No ${p.name} alerts' : 'No alerts',
          style: GoogleFonts.rajdhani(
              color: c.textSub, fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text('All clear ✓',
            style: GoogleFonts.rajdhani(color: c.textMuted, fontSize: 13)),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// ALERT CARD — with enhanced timestamp, vehicle details, and geofence support
// ─────────────────────────────────────────────────────────────────────────────
class _AlertCard extends StatefulWidget {
  final AlertModel                     alert;
  final AnimationController            pulseCtrl;
  final Color Function(AlertPriority)  severityColor;
  final VehicleAlertConfig?            vehicleConfig;

  const _AlertCard({
    super.key,
    required this.alert,
    required this.pulseCtrl,
    required this.severityColor,
    this.vehicleConfig,
  });

  @override
  State<_AlertCard> createState() => _AlertCardState();
}

class _AlertCardState extends State<_AlertCard>
    with SingleTickerProviderStateMixin {
  late bool              _unread;
  late AnimationController _flashCtrl;

  @override
  void initState() {
    super.initState();
    _unread    = !widget.alert.isRead;
    _flashCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 800));
    if (_unread) _flashCtrl.forward();
  }

  @override
  void didUpdateWidget(_AlertCard old) {
    super.didUpdateWidget(old);
    if (old.alert.isRead != widget.alert.isRead) {
      _unread = !widget.alert.isRead;
    }
  }

  @override
  void dispose() { _flashCtrl.dispose(); super.dispose(); }

  Color get _color => widget.severityColor(widget.alert.priority);

  bool get _isGeofenceAlert {
    return widget.alert.type == AlertType.geofenceEnter ||
           widget.alert.type == AlertType.geofenceExit;
  }

  String get _geofenceDirectionLabel {
    if (widget.alert.type == AlertType.geofenceEnter) return 'ENTERED';
    if (widget.alert.type == AlertType.geofenceExit) return 'EXITED';
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Dismissible(
      key: Key(widget.alert.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: _kRed.withOpacity(0.12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _kRed.withOpacity(0.25)),
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.delete_rounded, color: _kRed, size: 22),
          const SizedBox(height: 4),
          Text('Remove', style: GoogleFonts.rajdhani(color: _kRed, fontSize: 10)),
        ]),
      ),
      onDismissed: (_) {
        HapticFeedback.lightImpact();
        context.read<FleetProvider>().removeAlert(widget.alert.id);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Alert removed',
              style: GoogleFonts.rajdhani(color: Colors.white)),
          behavior: SnackBarBehavior.floating,
          backgroundColor: _kRed.withOpacity(0.85),
          duration: const Duration(seconds: 2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          margin: const EdgeInsets.all(12),
        ));
      },
      child: GestureDetector(
        onTap: () async {
          HapticFeedback.selectionClick();
          await context.read<FleetProvider>().acknowledgeAlert(widget.alert.id);
          if (mounted) setState(() => _unread = false);
        },
        onLongPress: () => _showDetails(context, c),
        child: AnimatedBuilder(
          animation: _flashCtrl,
          builder: (_, __) => AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: _unread
                  ? Color.lerp(c.card, _color.withOpacity(0.05),
                      _flashCtrl.value)!
                  : c.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _unread ? _color.withOpacity(0.35) : c.border,
                width: _unread ? 1.0 : 0.5,
              ),
              boxShadow: _unread
                  ? [BoxShadow(color: _color.withOpacity(0.08),
                      blurRadius: 12, offset: const Offset(0, 2))]
                  : null,
            ),
            child: Column(children: [
              _AccentBar(color: _color, unread: _unread, pulseCtrl: widget.pulseCtrl),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: _color.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: _color.withOpacity(0.25)),
                          ),
                          child: Icon(widget.alert.theme.icon, color: _color, size: 18),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      widget.alert.title,
                                      style: GoogleFonts.rajdhani(
                                        color: _unread ? c.textPrimary : c.textSub,
                                        fontSize: 14,
                                        fontWeight: _unread ? FontWeight.w700 : FontWeight.w600,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (_unread) ...[
                                    const SizedBox(width: 6),
                                    AnimatedBuilder(
                                      animation: widget.pulseCtrl,
                                      builder: (_, __) => Container(
                                        width: 7,
                                        height: 7,
                                        decoration: BoxDecoration(
                                          color: _color.withOpacity(0.5 + 0.5 * widget.pulseCtrl.value),
                                          shape: BoxShape.circle,
                                          boxShadow: [
                                            BoxShadow(
                                              color: _color.withOpacity(0.4 * widget.pulseCtrl.value),
                                              blurRadius: 6,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.access_time_rounded, color: c.textMuted, size: 10),
                                  const SizedBox(width: 3),
                                  Text(
                                    DateFormat('HH:mm:ss dd/MM').format(widget.alert.timestamp),
                                    style: GoogleFonts.rajdhani(
                                      color: c.textMuted,
                                      fontSize: 10,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(Icons.directions_car_rounded, color: c.textMuted, size: 10),
                                  const SizedBox(width: 3),
                                  Flexible(
                                    child: Text(
                                      widget.alert.displayVehicle.isNotEmpty
                                          ? widget.alert.displayVehicle
                                          : widget.alert.vehicleReg,
                                      style: GoogleFonts.rajdhani(
                                        color: c.textMuted,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: _color.withOpacity(0.15),
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                    child: Text(
                                      widget.alert.vehicleReg,
                                      style: GoogleFonts.rajdhani(
                                        color: _color,
                                        fontSize: 9,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                widget.alert.message,
                                style: GoogleFonts.rajdhani(
                                  color: c.textSub,
                                  fontSize: 12,
                                  height: 1.4,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 8),
                              Wrap(spacing: 6, runSpacing: 4, children: [
                                _badge(_color, widget.alert.priorityLabel, _color),
                                _badge(c.textMuted.withOpacity(0.25),
                                    widget.alert.theme.categoryLabel, c.textMuted),
                                if (_isGeofenceAlert)
                                  _badge(
                                    _kPurple.withOpacity(0.15),
                                    _geofenceDirectionLabel,
                                    _kPurple,
                                  ),
                                if ((widget.alert.speed ?? 0) > 0)
                                  _badge(c.border.withOpacity(0.5),
                                      '${widget.alert.speed!.toStringAsFixed(0)} km/h',
                                      c.textMuted),
                                if (widget.vehicleConfig != null &&
                                    (widget.alert.type == AlertType.overspeed ||
                                     widget.alert.type == AlertType.extremeOverspeed))
                                  _badge(_kPurple.withOpacity(0.15),
                                      'Limit: ${widget.vehicleConfig!.overspeedKmh.toStringAsFixed(0)} km/h',
                                      _kPurple),
                              ]),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: c.border)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if ((widget.alert.pocName ?? '').isNotEmpty) ...[
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.person_rounded, color: c.textMuted, size: 11),
                        const SizedBox(width: 3),
                        Text(
                          widget.alert.pocName!,
                          style: GoogleFonts.rajdhani(
                            color: c.textMuted,
                            fontSize: 10,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ]),
                    ],
                    if (widget.alert.isAcknowledged)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: _kGreen.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.check_circle_rounded, color: _kGreen, size: 11),
                          const SizedBox(width: 2),
                          Text(
                            'Acknowledged',
                            style: GoogleFonts.rajdhani(
                              color: _kGreen,
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ]),
                      ),
                  ],
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _badge(Color bg, String text, Color textColor) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: bg.withOpacity(0.15),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: bg.withOpacity(0.30)),
    ),
    child: Text(text, style: TextStyle(
        color: textColor, fontSize: 10,
        fontWeight: FontWeight.bold, letterSpacing: 0.3)),
  );

  void _showDetails(BuildContext context, AppColorScheme c) {
    showModalBottomSheet(
      context: context,
      backgroundColor: c.cardMid, isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _AlertDetailsSheet(
        alert: widget.alert,
        severityColor: widget.severityColor,
        vehicleConfig: widget.vehicleConfig,
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// ACCENT BAR
// ─────────────────────────────────────────────────────────────────────────────
class _AccentBar extends StatelessWidget {
  final Color color; final bool unread; final AnimationController pulseCtrl;
  const _AccentBar({required this.color, required this.unread, required this.pulseCtrl});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: pulseCtrl,
      builder: (_, __) => Container(
        height: 2,
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [
            Colors.transparent,
            color.withOpacity(unread ? 0.6 + 0.4 * pulseCtrl.value : 0.35),
            Colors.transparent,
          ]),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// ALERT DETAILS SHEET — with geofence and vehicle config info
// ─────────────────────────────────────────────────────────────────────────────
class _AlertDetailsSheet extends StatelessWidget {
  final AlertModel                    alert;
  final Color Function(AlertPriority) severityColor;
  final VehicleAlertConfig?           vehicleConfig;

  const _AlertDetailsSheet({
    required this.alert,
    required this.severityColor,
    this.vehicleConfig,
  });

  bool get _isGeofenceAlert =>
      alert.type == AlertType.geofenceEnter ||
      alert.type == AlertType.geofenceExit;

  @override
  Widget build(BuildContext context) {
    final c     = AppColors.of(context);
    final color = severityColor(alert.priority);

    return SingleChildScrollView(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          24, 24, 24, 24 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36, height: 4, margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                    color: c.border, borderRadius: BorderRadius.circular(10)),
              ),
            ),
            Row(children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: color.withOpacity(0.25)),
                ),
                child: Icon(alert.theme.icon, color: color, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(alert.title, style: GoogleFonts.rajdhani(
                      color: c.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
                  Row(children: [
                    Container(
                      margin: const EdgeInsets.only(top: 3),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: color.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: color.withOpacity(0.30)),
                      ),
                      child: Text(alert.priorityLabel.toUpperCase(),
                          style: GoogleFonts.rajdhani(
                              color: color, fontSize: 9, fontWeight: FontWeight.w800)),
                    ),
                    const SizedBox(width: 6),
                    Text(alert.theme.categoryLabel,
                        style: GoogleFonts.rajdhani(color: c.textMuted, fontSize: 11)),
                  ]),
                ]),
              ),
            ]),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.border.withOpacity(0.3),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.border),
              ),
              child: Text(alert.message, style: GoogleFonts.rajdhani(
                  color: c.textPrimary, fontSize: 12, height: 1.6)),
            ),
            const SizedBox(height: 16),
            GridView.count(
              crossAxisCount: 2, shrinkWrap: true,
              mainAxisSpacing: 12, crossAxisSpacing: 12,
              childAspectRatio: 2.5,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                _detailCard(c, 'Priority', alert.priorityLabel, color),
                _detailCard(c, 'Status',
                    alert.isAcknowledged ? 'Resolved' : 'Active',
                    alert.isAcknowledged ? _kGreen : _kOrange),
                _detailCard(c, 'Vehicle',
                    alert.displayVehicle.isNotEmpty
                        ? alert.displayVehicle : alert.vehicleReg,
                    _kBlue),
                if ((alert.pocName ?? '').isNotEmpty)
                  _detailCard(c, 'Driver', alert.pocName!, _kPurple),
                if ((alert.speed ?? 0) > 0)
                  _detailCard(c, 'Speed',
                      '${alert.speed!.toStringAsFixed(0)} km/h', _kOrange),
                if (_isGeofenceAlert)
                  _detailCard(c, 'Geofence',
                      alert.type == AlertType.geofenceEnter ? 'ENTERED' : 'EXITED',
                      _kPurple),
              ],
            ),

            if (_isGeofenceAlert) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _kPurple.withOpacity(0.06),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _kPurple.withOpacity(0.20)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Icon(
                        alert.type == AlertType.geofenceEnter
                            ? Icons.login_rounded
                            : Icons.logout_rounded,
                        color: _kPurple,
                        size: 14,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Geofence ${alert.type == AlertType.geofenceEnter ? "Entry" : "Exit"} Event',
                        style: GoogleFonts.rajdhani(
                          color: _kPurple,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    Text(
                      alert.message,
                      style: GoogleFonts.rajdhani(
                        color: c.textSub,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (vehicleConfig != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _kPurple.withOpacity(0.06),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _kPurple.withOpacity(0.20)),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Icon(Icons.tune_rounded, color: _kPurple, size: 13),
                    const SizedBox(width: 6),
                    Text('Active Alert Config for this Vehicle',
                        style: GoogleFonts.rajdhani(
                            color: _kPurple, fontSize: 11, fontWeight: FontWeight.w700)),
                  ]),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 4, children: [
                    _cfgBadge('Overspeed: ${vehicleConfig!.overspeedKmh.toStringAsFixed(0)} km/h'),
                    _cfgBadge('Extreme: ${vehicleConfig!.extremeOverspeedKmh.toStringAsFixed(0)} km/h'),
                    _cfgBadge('Idle: ${vehicleConfig!.idleMinutes.toStringAsFixed(0)} min'),
                    if (vehicleConfig!.enableLowFuel)
                      _cfgBadge('Low fuel: <${vehicleConfig!.lowFuelPercent.toStringAsFixed(0)}%'),
                    if (vehicleConfig!.enableLowBattery)
                      _cfgBadge('Low batt: <${vehicleConfig!.lowBatteryVoltage.toStringAsFixed(1)}V'),
                    if (vehicleConfig!.enableGeofence)
                      _cfgBadge('Geofence: Active'),
                  ]),
                ]),
              ),
            ],

            if (alert.hasLocation) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: c.cardMid,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: c.border),
                ),
                child: Row(children: [
                  const Icon(Icons.location_on_rounded, color: _kBlue, size: 14),
                  const SizedBox(width: 6),
                  Text(
                    '${alert.latitude?.toStringAsFixed(5)}, ${alert.longitude?.toStringAsFixed(5)}',
                    style: GoogleFonts.rajdhani(color: c.textSub, fontSize: 11),
                  ),
                ]),
              ),
            ],
            const SizedBox(height: 12),
            Row(children: [
              Icon(Icons.schedule_rounded, color: c.textMuted, size: 14),
              const SizedBox(width: 6),
              Text(
                DateFormat('MMM dd, yyyy  •  HH:mm:ss').format(alert.timestamp),
                style: GoogleFonts.rajdhani(color: c.textMuted, fontSize: 11),
              ),
            ]),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () {
                  context.read<FleetProvider>().acknowledgeAlert(alert.id);
                  Navigator.pop(context);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: color, foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  elevation: 0,
                ),
                icon: const Icon(Icons.done_rounded, size: 18),
                label: Text('Acknowledge Alert', style: GoogleFonts.rajdhani(
                    fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.3)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cfgBadge(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: _kPurple.withOpacity(0.10),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: _kPurple.withOpacity(0.20)),
    ),
    child: Text(label, style: GoogleFonts.rajdhani(
        color: _kPurple, fontSize: 9, fontWeight: FontWeight.w600)),
  );

  Widget _detailCard(AppColorScheme c, String label, String value, Color color) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withOpacity(0.20)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(label, style: GoogleFonts.rajdhani(
                color: c.textMuted, fontSize: 9,
                fontWeight: FontWeight.w600, letterSpacing: 0.5)),
            const SizedBox(height: 2),
            Text(value, style: GoogleFonts.rajdhani(
                color: color, fontSize: 12, fontWeight: FontWeight.w700),
                maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      );
}

// ═════════════════════════════════════════════════════════════════════════════
// 🆕 v4.0: 90-DAY ALERT HISTORY VIEWER
// ═════════════════════════════════════════════════════════════════════════════
class _AlertHistoryScreen extends StatefulWidget {
  const _AlertHistoryScreen();

  @override
  State<_AlertHistoryScreen> createState() => _AlertHistoryScreenState();
}

class _AlertHistoryScreenState extends State<_AlertHistoryScreen> {
  late Future<List<AlertModel>> _future;
  DateTimeRange? _range;
  String? _vehicleFilterId;
  AlertPriority? _priorityFilter;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _range = DateTimeRange(
      start: now.subtract(const Duration(days: 30)),
      end:   now,
    );
    _load();
  }

  void _load() {
    setState(() => _loading = true);
    _future = AlertHistoryStore.instance.loadByDateRange(
      from: _range!.start,
      to:   _range!.end.add(const Duration(days: 1)),
      vehicleId: _vehicleFilterId,
      limit: 5000,
    ).whenComplete(() {
      if (mounted) setState(() => _loading = false);
    });
  }

  Future<void> _pickDateRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime.now().subtract(const Duration(days: 90)),
      lastDate:  DateTime.now(),
      initialDateRange: _range,
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: ColorScheme.fromSeed(seedColor: _kBlue),
        ),
        child: child!,
      ),
    );
    if (picked != null && mounted) {
      _range = picked;
      _load();
    }
  }

  void _pickVehicleFilter() {
    final fleet = context.read<FleetProvider>();
    if (fleet.vehicles.isEmpty) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.of(context).cardMid,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _VehiclePickerSheet(
        vehicles: fleet.vehicles,
        configs:  const {},
        title:    'Filter by Vehicle',
        subtitle: 'Show history for one vehicle',
        currentSelectedId: _vehicleFilterId,
        showAllOption: true,
        onVehicleSelected: (vehicle) {
          Navigator.pop(context);
          setState(() => _vehicleFilterId = vehicle == null ? null : vehicle.id);
          _load();
        },
      ),
    );
  }

  Future<void> _exportCsv(List<AlertModel> alerts) async {
    if (alerts.isEmpty) return;
    try {
      final rows = <List<dynamic>>[
        [
          'Date', 'Time', 'Title', 'Vehicle Name', 'Vehicle Reg', 'Type',
          'Priority', 'Message', 'Speed (km/h)', 'Latitude', 'Longitude',
          'POC Name', 'POC Contact', 'Acknowledged',
        ],
        ...alerts.map((a) => [
          DateFormat('yyyy-MM-dd').format(a.timestamp),
          DateFormat('HH:mm:ss').format(a.timestamp),
          a.title, a.vehicleName, a.vehicleReg, a.type.name, a.priority.name,
          a.message,
          a.speed?.toStringAsFixed(1) ?? '',
          a.latitude?.toStringAsFixed(6) ?? '',
          a.longitude?.toStringAsFixed(6) ?? '',
          a.pocName ?? '', a.pocContact ?? '',
          a.isAcknowledged ? 'Yes' : 'No',
        ]),
      ];
      final csv = const ListToCsvConverter().convert(rows);
      final dir = await getTemporaryDirectory();
      final fname = 'nviq_history_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.csv';
      final file = File('${dir.path}/$fname');
      await file.writeAsString(csv);
      await Share.shareXFiles(
        [XFile(file.path)],
        subject: 'NVIQ Alert History',
        text: 'Exported ${alerts.length} alerts from NVIQ',
      );
    } catch (_) {}
  }

  Color _severityColor(AlertPriority p) => switch (p) {
    AlertPriority.critical => _kRed,
    AlertPriority.high     => _kOrange,
    AlertPriority.medium   => _kAmber,
    AlertPriority.low      => _kGreen,
  };

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.card,
        elevation: 0,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Alert History', style: GoogleFonts.rajdhani(
              color: c.textPrimary, fontWeight: FontWeight.w700, fontSize: 18)),
          Text('${DateFormat('dd MMM').format(_range!.start)} – ${DateFormat('dd MMM yyyy').format(_range!.end)}',
              style: GoogleFonts.rajdhani(color: c.textMuted, fontSize: 11)),
        ]),
        actions: [
          IconButton(
            icon: Stack(clipBehavior: Clip.none, children: [
              Icon(Icons.directions_car_rounded,
                  color: _vehicleFilterId != null ? _kBlue : c.textMuted, size: 20),
              if (_vehicleFilterId != null)
                Positioned(
                  right: -2, top: -2,
                  child: Container(
                    width: 7, height: 7,
                    decoration: BoxDecoration(
                      color: _kBlue, shape: BoxShape.circle,
                      border: Border.all(color: c.card, width: 1.5),
                    ),
                  ),
                ),
            ]),
            tooltip: 'Filter by vehicle',
            onPressed: _pickVehicleFilter,
          ),
          IconButton(
            icon: Icon(Icons.date_range_rounded, color: c.textMuted, size: 20),
            tooltip: 'Pick date range',
            onPressed: _pickDateRange,
          ),
        ],
      ),
      body: FutureBuilder<List<AlertModel>>(
        future: _future,
        builder: (_, snap) {
          if (!snap.hasData || _loading) {
            return const Center(child: CircularProgressIndicator(color: _kBlue));
          }
          var alerts = snap.data!;
          if (_priorityFilter != null) {
            alerts = alerts.where((a) => a.priority == _priorityFilter).toList();
          }
          return Column(children: [
            // Summary banner
            Container(
              margin: const EdgeInsets.fromLTRB(12, 12, 12, 6),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [
                  _kBlue.withOpacity(0.10), _kPurple.withOpacity(0.08),
                ]),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _kBlue.withOpacity(0.25)),
              ),
              child: Row(children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _kBlue.withOpacity(0.18),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.history_rounded,
                      color: _kBlue, size: 18),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${alerts.length} alerts found',
                        style: GoogleFonts.rajdhani(
                            color: c.textPrimary, fontSize: 14,
                            fontWeight: FontWeight.w700)),
                    Text('90-day persistent history',
                        style: GoogleFonts.rajdhani(
                            color: c.textMuted, fontSize: 10)),
                  ]),
                ),
                if (alerts.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.download_rounded, color: _kGreen, size: 20),
                    tooltip: 'Export to CSV',
                    onPressed: () => _exportCsv(alerts),
                  ),
              ]),
            ),
            // Priority filter chips
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  _historyChip(c, 'All', null),
                  _historyChip(c, 'Critical', AlertPriority.critical),
                  _historyChip(c, 'High',     AlertPriority.high),
                  _historyChip(c, 'Medium',   AlertPriority.medium),
                  _historyChip(c, 'Low',      AlertPriority.low),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Expanded(
              child: alerts.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                                color: c.border.withOpacity(0.4),
                                shape: BoxShape.circle),
                            child: Icon(Icons.event_busy_rounded,
                                color: c.textMuted, size: 48),
                          ),
                          const SizedBox(height: 16),
                          Text('No alerts in this range',
                              style: GoogleFonts.rajdhani(
                                  color: c.textSub, fontSize: 14,
                                  fontWeight: FontWeight.w700)),
                          const SizedBox(height: 4),
                          Text('Try a different date range',
                              style: GoogleFonts.rajdhani(
                                  color: c.textMuted, fontSize: 11)),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                      itemCount: alerts.length,
                      itemBuilder: (_, i) {
                        final a = alerts[i];
                        final color = _severityColor(a.priority);
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: c.card,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: c.border),
                          ),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: color.withOpacity(0.12),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: color.withOpacity(0.25)),
                              ),
                              child: Icon(a.theme.icon, color: color, size: 14),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(children: [
                                    Expanded(
                                      child: Text(a.title,
                                          style: GoogleFonts.rajdhani(
                                              color: c.textPrimary,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700),
                                          maxLines: 1, overflow: TextOverflow.ellipsis),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: color.withOpacity(0.12),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(color: color.withOpacity(0.25)),
                                      ),
                                      child: Text(a.priorityLabel,
                                          style: GoogleFonts.rajdhani(
                                              color: color, fontSize: 8,
                                              fontWeight: FontWeight.w800)),
                                    ),
                                  ]),
                                  const SizedBox(height: 3),
                                  Text(
                                      '${a.vehicleReg} · ${DateFormat('dd MMM yyyy HH:mm').format(a.timestamp)}',
                                      style: GoogleFonts.rajdhani(
                                          color: c.textMuted, fontSize: 10)),
                                  const SizedBox(height: 6),
                                  Text(a.message,
                                      style: GoogleFonts.rajdhani(
                                          color: c.textSub, fontSize: 11,
                                          height: 1.4),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis),
                                  if (a.isAcknowledged) ...[
                                    const SizedBox(height: 6),
                                    Row(mainAxisSize: MainAxisSize.min, children: [
                                      const Icon(Icons.check_circle_rounded,
                                          color: _kGreen, size: 10),
                                      const SizedBox(width: 3),
                                      Text('Acknowledged',
                                          style: GoogleFonts.rajdhani(
                                              color: _kGreen, fontSize: 9,
                                              fontWeight: FontWeight.w700)),
                                    ]),
                                  ],
                                ],
                              ),
                            ),
                          ]),
                        );
                      },
                    ),
            ),
          ]);
        },
      ),
    );
  }

  Widget _historyChip(AppColorScheme c, String label, AlertPriority? p) {
    final isActive = _priorityFilter == p;
    final color = p == null ? _kBlue : _severityColor(p);
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: () => setState(() => _priorityFilter = isActive ? null : p),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: isActive ? color.withOpacity(0.18) : c.card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
                color: isActive ? color.withOpacity(0.50) : c.border),
          ),
          child: Center(
            child: Text(label, style: GoogleFonts.rajdhani(
                color: isActive ? color : c.textMuted,
                fontSize: 11, fontWeight: FontWeight.w700)),
          ),
        ),
      ),
    );
  }
}