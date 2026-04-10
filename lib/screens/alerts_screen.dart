import 'dart:async';
import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';

// ─────────────────────────────────────────────────────────────────────────────
// THEME CONSTANTS — unified with dashboard & live tracking
// ─────────────────────────────────────────────────────────────────────────────
const _bgDark      = Color(0xff08080c);
const _cardDark    = Color(0xff12121e);
const _surface     = Color(0xff1a1a2e);
const _accentBlue  = Color(0xff3b82f6);
const _statusGreen = Color(0xff10b981);

// ─────────────────────────────────────────────────────────────────────────────
// 1. ENUMS
// ─────────────────────────────────────────────────────────────────────────────
enum AlertPriority { critical, high, medium, low }

enum AlertType {
  // ── Your 5 confirmed sound alerts ──────────────────────────────────────────
  geofenceExit,           // geofence.mpeg
  idle,                   // idle.mpeg
  ignitionOff,            // ignition off.mpeg
  ignitionOn,             // ignition on.mpeg
  parking,                // parking alert.mpeg

  // ── Additional important alerts (sounds to be added later) ─────────────────
  overspeed,
  harshBraking,
  harshAcceleration,
  powerCut,
  lowFuel,
  lowBattery,
  gpsLost,
  geofenceEnter,
  unauthorizedMovement,
  engineOverheat,
  maintenanceDue,
}

// ─────────────────────────────────────────────────────────────────────────────
// 2. ALERT THEME — icon, color, sound per type
// ─────────────────────────────────────────────────────────────────────────────
class AlertTheme {
  final Color    primary;
  final IconData icon;
  final String   soundFile; // '' = no sound yet
  final String   categoryLabel;

  const AlertTheme({
    required this.primary,
    required this.icon,
    required this.soundFile,
    required this.categoryLabel,
  });

  static AlertTheme of(AlertType type) {
    switch (type) {
      // ── Confirmed sounds ──────────────────────────────────────────────────
      case AlertType.geofenceExit:
        return const AlertTheme(
          primary:       Color(0xfff59e0b),
          icon:          Icons.location_off_rounded,
          soundFile:     'geofence.mpeg',
          categoryLabel: 'Geofence',
        );
      case AlertType.geofenceEnter:
        return const AlertTheme(
          primary:       Color(0xff10b981),
          icon:          Icons.location_on_rounded,
          soundFile:     'geofence.mpeg',
          categoryLabel: 'Geofence',
        );
      case AlertType.idle:
        return const AlertTheme(
          primary:       Color(0xfff97316),
          icon:          Icons.hourglass_bottom_rounded,
          soundFile:     'idle.mpeg',
          categoryLabel: 'Engine',
        );
      case AlertType.ignitionOff:
        return const AlertTheme(
          primary:       Color(0xff94a3b8),
          icon:          Icons.power_settings_new_rounded,
          soundFile:     'ignition off.mpeg',
          categoryLabel: 'Ignition',
        );
      case AlertType.ignitionOn:
        return const AlertTheme(
          primary:       Color(0xff3b82f6),
          icon:          Icons.flash_on_rounded,
          soundFile:     'ignition on.mpeg',
          categoryLabel: 'Ignition',
        );
      case AlertType.parking:
        return const AlertTheme(
          primary:       Color(0xff6366f1),
          icon:          Icons.local_parking_rounded,
          soundFile:     'parking alert.mpeg',
          categoryLabel: 'Parking',
        );

      // ── Additional alerts (sound = '' → silent for now) ───────────────────
      case AlertType.overspeed:
        return const AlertTheme(
          primary:       Color(0xffef4444),
          icon:          Icons.speed_rounded,
          soundFile:     '',
          categoryLabel: 'Speed',
        );
      case AlertType.harshBraking:
        return const AlertTheme(
          primary:       Color(0xffa855f7),
          icon:          Icons.crisis_alert_rounded,
          soundFile:     '',
          categoryLabel: 'Driving',
        );
      case AlertType.harshAcceleration:
        return const AlertTheme(
          primary:       Color(0xffe879f9),
          icon:          Icons.arrow_upward_rounded,
          soundFile:     '',
          categoryLabel: 'Driving',
        );
      case AlertType.powerCut:
        return const AlertTheme(
          primary:       Color(0xffef4444),
          icon:          Icons.power_off_rounded,
          soundFile:     '',
          categoryLabel: 'Power',
        );
      case AlertType.lowFuel:
        return const AlertTheme(
          primary:       Color(0xfffbbf24),
          icon:          Icons.local_gas_station_rounded,
          soundFile:     '',
          categoryLabel: 'Fuel',
        );
      case AlertType.lowBattery:
        return const AlertTheme(
          primary:       Color(0xfffbbf24),
          icon:          Icons.battery_alert_rounded,
          soundFile:     '',
          categoryLabel: 'Battery',
        );
      case AlertType.gpsLost:
        return const AlertTheme(
          primary:       Color(0xffef4444),
          icon:          Icons.gps_off_rounded,
          soundFile:     '',
          categoryLabel: 'GPS',
        );
      case AlertType.unauthorizedMovement:
        return const AlertTheme(
          primary:       Color(0xfff97316),
          icon:          Icons.security_rounded,
          soundFile:     '',
          categoryLabel: 'Security',
        );
      case AlertType.engineOverheat:
        return const AlertTheme(
          primary:       Color(0xffff6b35),
          icon:          Icons.thermostat_rounded,
          soundFile:     '',
          categoryLabel: 'Engine',
        );
      case AlertType.maintenanceDue:
        return const AlertTheme(
          primary:       Color(0xff84cc16),
          icon:          Icons.build_rounded,
          soundFile:     '',
          categoryLabel: 'Maintenance',
        );
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 3. ALERT MODEL — updated with vehicleReg as primary ID + pocName/pocContact
// ─────────────────────────────────────────────────────────────────────────────
class AlertModel {
  final String        id;
  final String        vehicleId;
  final String        vehicleReg;    // primary display identifier
  final String?       pocName;       // driver / POC name
  final String?       pocContact;    // driver / POC contact
  final String        vehicleType;   // matches dashboard 8 types
  final String        title;
  final String        message;
  final AlertType     type;
  final AlertPriority priority;
  final DateTime      timestamp;
  final double?       speed;
  final double?       latitude;
  final double?       longitude;
  bool isAcknowledged;
  bool isRead;

  AlertModel({
    required this.id,
    required this.vehicleId,
    required this.vehicleReg,
    this.pocName,
    this.pocContact,
    this.vehicleType = 'car',
    required this.title,
    required this.message,
    required this.type,
    required this.priority,
    required this.timestamp,
    this.speed,
    this.latitude,
    this.longitude,
    this.isAcknowledged = false,
    this.isRead         = false,
  });

  AlertTheme get theme => AlertTheme.of(type);

  String get priorityLabel {
    switch (priority) {
      case AlertPriority.critical: return 'CRITICAL';
      case AlertPriority.high:     return 'HIGH';
      case AlertPriority.medium:   return 'MEDIUM';
      case AlertPriority.low:      return 'LOW';
    }
  }

  Color get priorityColor {
    switch (priority) {
      case AlertPriority.critical: return const Color(0xffef4444);
      case AlertPriority.high:     return const Color(0xfff97316);
      case AlertPriority.medium:   return const Color(0xff3b82f6);
      case AlertPriority.low:      return const Color(0xff94a3b8);
    }
  }

  bool get isUrgent =>
      priority == AlertPriority.critical || priority == AlertPriority.high;

  factory AlertModel.fromJson(Map<String, dynamic> j) {
    try {
      return AlertModel(
        id: j['id']?.toString() ??
            'alert_${DateTime.now().millisecondsSinceEpoch}',
        vehicleId:   j['vehicleId']?.toString() ?? '',
        vehicleReg:  j['vehicleReg']?.toString() ??
                     j['vehicleNumber']?.toString() ?? 'N/A',
        pocName:     j['pocName']?.toString() ?? j['driverName']?.toString(),
        pocContact:  j['pocContact']?.toString() ?? j['driverPhone']?.toString(),
        vehicleType: j['vehicleType']?.toString() ?? 'car',
        title:       j['title']   ?? 'Alert',
        message:     j['message'] ?? '',
        type:        _parseType(j['type']),
        priority:    _parsePriority(j['priority']),
        timestamp:   _parseTs(j['timestamp'] ?? j['time'] ?? j['createdAt']),
        speed:       (j['speed'] as num?)?.toDouble(),
        latitude:    (j['latitude']  ?? j['lat']) as double?,
        longitude:   (j['longitude'] ?? j['lng']) as double?,
        isAcknowledged: j['isAcknowledged'] ?? false,
        isRead:         j['isRead']          ?? false,
      );
    } catch (e) {
      debugPrint('AlertModel.fromJson error: $e');
      return AlertModel(
        id: 'err_${DateTime.now().millisecondsSinceEpoch}',
        vehicleId: '', vehicleReg: 'N/A',
        title: 'Parse Error', message: 'Failed to parse alert',
        type: AlertType.lowFuel, priority: AlertPriority.low,
        timestamp: DateTime.now(),
      );
    }
  }

  Map<String, dynamic> toJson() => {
        'id': id, 'vehicleId': vehicleId, 'vehicleReg': vehicleReg,
        'pocName': pocName, 'pocContact': pocContact,
        'vehicleType': vehicleType,
        'title': title, 'message': message,
        'type': type.name, 'priority': priority.name,
        'timestamp': timestamp.toIso8601String(),
        'speed': speed, 'latitude': latitude, 'longitude': longitude,
        'isAcknowledged': isAcknowledged, 'isRead': isRead,
      };

  static AlertType _parseType(dynamic v) {
    if (v == null) return AlertType.idle;
    final s = v.toString().toLowerCase().replaceAll(' ', '').replaceAll('_', '');
    for (final e in AlertType.values) {
      if (s.contains(e.name.toLowerCase())) return e;
    }
    return AlertType.idle;
  }

  static AlertPriority _parsePriority(dynamic v) {
    if (v == null) return AlertPriority.low;
    final s = v.toString().toLowerCase();
    for (final e in AlertPriority.values) {
      if (s.contains(e.name)) return e;
    }
    return AlertPriority.low;
  }

  static DateTime _parseTs(dynamic v) {
    try {
      if (v == null)        return DateTime.now();
      if (v is DateTime)    return v;
      if (v is String)      return DateTime.parse(v);
      if (v is int)         return DateTime.fromMillisecondsSinceEpoch(v);
    } catch (_) {}
    return DateTime.now();
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 4. API STUB
// ─────────────────────────────────────────────────────────────────────────────
class _ApiService {
  static Future<List<dynamic>> fetchAlerts() async {
    // Replace with your actual endpoint:
    // final res = await http.get(Uri.parse('https://yourapi.com/alerts'));
    // if (res.statusCode == 200) return jsonDecode(res.body);
    return [];
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 5. ALERTS SCREEN
// ─────────────────────────────────────────────────────────────────────────────
class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen>
    with SingleTickerProviderStateMixin {
  final AudioPlayer _audio = AudioPlayer();

  List<AlertModel> _alerts   = [];
  bool             _loading  = true;
  String?          _filter;   // null = all, else AlertType.name
  Timer?           _pollTimer;

  // Tab controller for priority filter tabs
  late TabController _tabCtrl;

  static const _tabs = ['All', 'Critical', 'High', 'Medium', 'Low'];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: _tabs.length, vsync: this);
    _load();
    _pollTimer = Timer.periodic(const Duration(seconds: 15), (_) => _poll());
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _pollTimer?.cancel();
    _audio.dispose();
    super.dispose();
  }

  // ── Data ───────────────────────────────────────────────────────────────────
  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final raw = await _ApiService.fetchAlerts();
      final fetched = raw
          .map((e) => AlertModel.fromJson(e as Map<String, dynamic>))
          .toList();
      setState(() {
        _alerts  = fetched.isEmpty ? _demoAlerts() : fetched;
        _loading = false;
      });
    } catch (e) {
      debugPrint('Alerts load error: $e');
      setState(() { _alerts = _demoAlerts(); _loading = false; });
    }
  }

  Future<void> _poll() async {
    try {
      final raw = await _ApiService.fetchAlerts();
      if (raw.isEmpty) return;
      final fresh = raw
          .map((e) => AlertModel.fromJson(e as Map<String, dynamic>))
          .where((a) => !_alerts.any((x) => x.id == a.id))
          .toList();
      if (fresh.isNotEmpty && mounted) {
        setState(() => _alerts.insertAll(0, fresh));
        for (final a in fresh) await _playSound(a);
      }
    } catch (e) {
      debugPrint('Alert poll error: $e');
    }
  }

  Future<void> _playSound(AlertModel alert) async {
    final sf = alert.theme.soundFile;
    if (sf.isEmpty) return; // sound not yet added
    try {
      await _audio.stop();
      await _audio.play(AssetSource('sounds/$sf'));
    } catch (e) {
      debugPrint('Audio error: $e');
    }
  }

  // ── Demo data — one alert per type so you can see all cards ───────────────
  List<AlertModel> _demoAlerts() => [
        AlertModel(
          id: 'a1', vehicleId: 'v1',
          vehicleReg: 'DL01AB1234', pocName: 'Rahul Sharma',
          pocContact: '+91 98765 43210', vehicleType: 'truck',
          title: '🚨 Overspeed Alert',
          message: 'Vehicle exceeded 90 km/h limit on NH-19. Current speed: 104 km/h.',
          type: AlertType.overspeed, priority: AlertPriority.critical,
          timestamp: DateTime.now().subtract(const Duration(minutes: 3)),
          speed: 104,
        ),
        AlertModel(
          id: 'a2', vehicleId: 'v2',
          vehicleReg: 'MH04CD5678', pocName: 'Priya Singh',
          pocContact: '+91 91234 56789', vehicleType: 'car',
          title: 'Geofence Exit',
          message: 'Vehicle left the assigned zone boundary near Sector 18, Noida.',
          type: AlertType.geofenceExit, priority: AlertPriority.high,
          timestamp: DateTime.now().subtract(const Duration(minutes: 8)),
          latitude: 28.5704, longitude: 77.3219,
        ),
        AlertModel(
          id: 'a3', vehicleId: 'v1',
          vehicleReg: 'DL01AB1234', pocName: 'Rahul Sharma',
          pocContact: '+91 98765 43210', vehicleType: 'truck',
          title: 'Ignition ON',
          message: 'Engine started at Okhla Industrial Area, Delhi.',
          type: AlertType.ignitionOn, priority: AlertPriority.medium,
          timestamp: DateTime.now().subtract(const Duration(minutes: 22)),
        ),
        AlertModel(
          id: 'a4', vehicleId: 'v3',
          vehicleReg: 'UP32EF9012', pocName: 'Amit Verma',
          vehicleType: 'auto',
          title: 'Ignition OFF',
          message: 'Engine switched off at Agra Depot. Trip ended.',
          type: AlertType.ignitionOff, priority: AlertPriority.low,
          timestamp: DateTime.now().subtract(const Duration(minutes: 35)),
        ),
        AlertModel(
          id: 'a5', vehicleId: 'v4',
          vehicleReg: 'RJ14GH3456', pocName: 'Suresh Kumar',
          pocContact: '+91 87654 32109', vehicleType: 'bus',
          title: 'Idle Alert',
          message: 'Vehicle has been idling for 18 minutes at Jaipur Bus Stand. Engine on but stationary.',
          type: AlertType.idle, priority: AlertPriority.medium,
          timestamp: DateTime.now().subtract(const Duration(minutes: 18)),
          speed: 0,
        ),
        AlertModel(
          id: 'a6', vehicleId: 'v5',
          vehicleReg: 'GJ01IJ7890', pocName: 'Meera Patel',
          vehicleType: 'van',
          title: 'Parking Alert',
          message: 'Vehicle parked in a no-parking zone near Ahmedabad Railway Station.',
          type: AlertType.parking, priority: AlertPriority.high,
          timestamp: DateTime.now().subtract(const Duration(minutes: 45)),
          latitude: 23.0225, longitude: 72.5714,
        ),
        AlertModel(
          id: 'a7', vehicleId: 'v2',
          vehicleReg: 'MH04CD5678', pocName: 'Priya Singh',
          vehicleType: 'car',
          title: 'Geofence Entry',
          message: 'Vehicle entered the delivery zone at Bandra, Mumbai.',
          type: AlertType.geofenceEnter, priority: AlertPriority.low,
          timestamp: DateTime.now().subtract(const Duration(hours: 1)),
        ),
        AlertModel(
          id: 'a8', vehicleId: 'v6',
          vehicleReg: 'KA05KL2345', pocName: 'Deepak Nair',
          pocContact: '+91 76543 21098', vehicleType: 'ambulance',
          title: 'Harsh Braking',
          message: 'Sudden braking event detected at 72 km/h on Hosur Road, Bangalore.',
          type: AlertType.harshBraking, priority: AlertPriority.high,
          timestamp: DateTime.now().subtract(const Duration(hours: 1, minutes: 10)),
          speed: 72,
        ),
        AlertModel(
          id: 'a9', vehicleId: 'v7',
          vehicleReg: 'TN09MN6789', vehicleType: 'tractor',
          title: '⚡ Power Cut',
          message: 'External power disconnected. Possible tampering detected on NH-44.',
          type: AlertType.powerCut, priority: AlertPriority.critical,
          timestamp: DateTime.now().subtract(const Duration(hours: 1, minutes: 30)),
        ),
        AlertModel(
          id: 'a10', vehicleId: 'v3',
          vehicleReg: 'UP32EF9012', pocName: 'Amit Verma',
          vehicleType: 'auto',
          title: 'Low Fuel',
          message: 'Fuel level dropped to 12%. Nearest fuel station: 3.2 km away.',
          type: AlertType.lowFuel, priority: AlertPriority.medium,
          timestamp: DateTime.now().subtract(const Duration(hours: 2)),
        ),
        AlertModel(
          id: 'a11', vehicleId: 'v5',
          vehicleReg: 'GJ01IJ7890', vehicleType: 'van',
          title: 'GPS Signal Lost',
          message: 'GPS signal lost for over 5 minutes. Last known location: NH-8, Gujarat.',
          type: AlertType.gpsLost, priority: AlertPriority.high,
          timestamp: DateTime.now().subtract(const Duration(hours: 2, minutes: 15)),
        ),
        AlertModel(
          id: 'a12', vehicleId: 'v8',
          vehicleReg: 'WB20OP4321', pocName: 'Sourav Das',
          vehicleType: 'truck',
          title: 'Unauthorized Movement',
          message: 'Vehicle moved outside scheduled hours (11:45 PM) near Kolkata Port.',
          type: AlertType.unauthorizedMovement, priority: AlertPriority.critical,
          timestamp: DateTime.now().subtract(const Duration(hours: 3)),
        ),
        AlertModel(
          id: 'a13', vehicleId: 'v6',
          vehicleReg: 'KA05KL2345', vehicleType: 'ambulance',
          title: 'Engine Overheat',
          message: 'Coolant temperature reached 108°C. Immediate service recommended.',
          type: AlertType.engineOverheat, priority: AlertPriority.critical,
          timestamp: DateTime.now().subtract(const Duration(hours: 3, minutes: 30)),
        ),
        AlertModel(
          id: 'a14', vehicleId: 'v4',
          vehicleReg: 'RJ14GH3456', pocName: 'Suresh Kumar',
          vehicleType: 'bus',
          title: 'Maintenance Due',
          message: 'Scheduled service overdue by 1,200 km. Last service: 45 days ago.',
          type: AlertType.maintenanceDue, priority: AlertPriority.medium,
          timestamp: DateTime.now().subtract(const Duration(hours: 4)),
        ),
      ];

  // ── Filtered list based on selected tab ───────────────────────────────────
  List<AlertModel> get _filtered {
    final tab = _tabs[_tabCtrl.index];
    if (tab == 'All') return _alerts;
    final p = AlertPriority.values.firstWhere(
        (e) => e.name.toLowerCase() == tab.toLowerCase());
    return _alerts.where((a) => a.priority == p).toList();
  }

  // ── Build ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final critical = _alerts.where((a) => a.priority == AlertPriority.critical).length;
    final unread   = _alerts.where((a) => !a.isRead).length;

    return Scaffold(
      backgroundColor: _bgDark,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(critical, unread),
            _buildStatsRow(),
            _buildTabBar(),
            Expanded(
              child: _loading
                  ? const Center(
                      child: CircularProgressIndicator(color: _accentBlue))
                  : _filtered.isEmpty
                      ? _buildEmptyState()
                      : _buildAlertList(),
            ),
          ],
        ),
      ),
    );
  }

  // ── HEADER ─────────────────────────────────────────────────────────────────
  Widget _buildHeader(int critical, int unread) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      color: _bgDark,
      child: Row(
        children: [
          GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.07),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12),
              ),
              child: const Icon(Icons.arrow_back_ios_new_rounded,
                  color: Colors.white, size: 18),
            ),
          ),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Fleet Alerts',
                  style: GoogleFonts.poppins(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold)),
              Text(
                '$unread unread · ${_alerts.length} total',
                style: GoogleFonts.poppins(
                    color: critical > 0
                        ? const Color(0xffef4444)
                        : Colors.white38,
                    fontSize: 11),
              ),
            ],
          ),
          const Spacer(),
          // Refresh
          _headerBtn(Icons.refresh_rounded, _load),
          const SizedBox(width: 8),
          // Mark all read
          _headerBtn(Icons.done_all_rounded, () {
            setState(() {
              for (final a in _alerts) { a.isRead = true; }
            });
          }, color: _statusGreen),
          const SizedBox(width: 8),
          // Clear all
          _headerBtn(Icons.delete_sweep_rounded, () {
            setState(() => _alerts.clear());
          }, color: const Color(0xffef4444)),
        ],
      ),
    );
  }

  Widget _headerBtn(IconData icon, VoidCallback onTap, {Color? color}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(
          color: (color ?? Colors.white).withOpacity(0.07),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: (color ?? Colors.white).withOpacity(0.15)),
        ),
        child: Icon(icon, color: color ?? Colors.white70, size: 18),
      ),
    );
  }

  // ── STATS ROW ──────────────────────────────────────────────────────────────
  Widget _buildStatsRow() {
    final counts = {
      AlertPriority.critical: _alerts.where((a) => a.priority == AlertPriority.critical).length,
      AlertPriority.high:     _alerts.where((a) => a.priority == AlertPriority.high).length,
      AlertPriority.medium:   _alerts.where((a) => a.priority == AlertPriority.medium).length,
      AlertPriority.low:      _alerts.where((a) => a.priority == AlertPriority.low).length,
    };

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
      decoration: BoxDecoration(
        color: _cardDark,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(
        children: [
          _statChip('Total',    '${_alerts.length}', _accentBlue,
              Icons.notifications_rounded),
          _vLine(),
          _statChip('Critical', '${counts[AlertPriority.critical]}',
              const Color(0xffef4444), Icons.priority_high_rounded),
          _vLine(),
          _statChip('High',     '${counts[AlertPriority.high]}',
              const Color(0xfff97316), Icons.warning_amber_rounded),
          _vLine(),
          _statChip('Medium',   '${counts[AlertPriority.medium]}',
              _accentBlue, Icons.info_rounded),
          _vLine(),
          _statChip('Low',      '${counts[AlertPriority.low]}',
              Colors.white38, Icons.circle_rounded),
        ],
      ),
    );
  }

  Widget _statChip(String label, String val, Color color, IconData icon) {
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 16),
          const SizedBox(height: 4),
          Text(val,
              style: GoogleFonts.poppins(
                  color: color,
                  fontSize: 16,
                  fontWeight: FontWeight.bold)),
          Text(label,
              style: const TextStyle(color: Colors.white38, fontSize: 9),
              overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }

  Widget _vLine() => Container(
      width: 1, height: 36, color: Colors.white10,
      margin: const EdgeInsets.symmetric(horizontal: 2));

  // ── TAB BAR ────────────────────────────────────────────────────────────────
  Widget _buildTabBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      decoration: BoxDecoration(
        color: _cardDark,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: TabBar(
        controller: _tabCtrl,
        onTap: (_) => setState(() {}),
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        indicator: BoxDecoration(
          color: _accentBlue.withOpacity(0.2),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _accentBlue.withOpacity(0.5)),
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        labelColor: Colors.white,
        unselectedLabelColor: Colors.white38,
        labelStyle: GoogleFonts.poppins(
            fontSize: 12, fontWeight: FontWeight.w600),
        unselectedLabelStyle: GoogleFonts.poppins(fontSize: 12),
        tabs: _tabs
            .map((t) => Tab(text: t, height: 38))
            .toList(),
      ),
    );
  }

  // ── ALERT LIST ─────────────────────────────────────────────────────────────
  Widget _buildAlertList() {
    final list = _filtered;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      itemCount: list.length,
      itemBuilder: (_, i) => _AlertCard(
        alert:      list[i],
        onAck:      () => setState(() => list[i].isAcknowledged = !list[i].isAcknowledged),
        onRead:     () => setState(() => list[i].isRead = true),
        onDelete:   () => setState(() => _alerts.remove(list[i])),
        onTrack:    () => _playSound(list[i]), // hook into live tracking nav
        playSound:  () => _playSound(list[i]),
      ).animate().slideY(begin: 0.15, end: 0, duration: 300.ms,
          delay: (i * 40).ms, curve: Curves.easeOut)
       .fadeIn(duration: 250.ms, delay: (i * 40).ms),
    );
  }

  // ── EMPTY STATE ────────────────────────────────────────────────────────────
  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: _statusGreen.withOpacity(0.08),
              shape: BoxShape.circle,
              border: Border.all(
                  color: _statusGreen.withOpacity(0.2), width: 2),
            ),
            child: const Icon(LucideIcons.shieldCheck,
                color: _statusGreen, size: 52),
          ),
          const SizedBox(height: 20),
          Text('All Clear',
              style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text('No alerts in this category',
              style: GoogleFonts.poppins(
                  color: Colors.white38, fontSize: 13)),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 6. ALERT CARD WIDGET
// ─────────────────────────────────────────────────────────────────────────────
class _AlertCard extends StatefulWidget {
  final AlertModel  alert;
  final VoidCallback onAck;
  final VoidCallback onRead;
  final VoidCallback onDelete;
  final VoidCallback onTrack;
  final VoidCallback playSound;

  const _AlertCard({
    required this.alert,
    required this.onAck,
    required this.onRead,
    required this.onDelete,
    required this.onTrack,
    required this.playSound,
  });

  @override
  State<_AlertCard> createState() => _AlertCardState();
}

class _AlertCardState extends State<_AlertCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final a      = widget.alert;
    final theme  = a.theme;
    final color  = theme.primary;
    final isUrgent = a.isUrgent;

    return GestureDetector(
      onTap: () {
        setState(() => _expanded = !_expanded);
        if (!a.isRead) widget.onRead();
        if (!a.isRead) widget.playSound();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: _cardDark,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: a.isRead
                ? color.withOpacity(0.18)
                : color.withOpacity(0.55),
            width: a.isRead ? 1 : 1.5,
          ),
          boxShadow: isUrgent && !a.isRead
              ? [BoxShadow(color: color.withOpacity(0.15),
                    blurRadius: 16, offset: const Offset(0, 4))]
              : [],
        ),
        child: Column(
          children: [
            // ── Collapsed header ────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Icon badge
                  Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: color.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: color.withOpacity(0.3)),
                    ),
                    child: Icon(theme.icon, color: color, size: 20),
                  ),
                  const SizedBox(width: 12),

                  // Title + meta
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                a.title,
                                style: GoogleFonts.poppins(
                                  color: a.isRead
                                      ? Colors.white70
                                      : Colors.white,
                                  fontSize: 13,
                                  fontWeight: a.isRead
                                      ? FontWeight.w500
                                      : FontWeight.bold,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 6),
                            // Priority badge
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: a.priorityColor.withOpacity(0.15),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                    color: a.priorityColor.withOpacity(0.4)),
                              ),
                              child: Text(
                                a.priorityLabel,
                                style: TextStyle(
                                    color: a.priorityColor,
                                    fontSize: 8,
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        // Vehicle reg + driver
                        Row(
                          children: [
                            Icon(Icons.directions_car_rounded,
                                color: color, size: 12),
                            const SizedBox(width: 4),
                            Text(a.vehicleReg,
                                style: TextStyle(
                                    color: color,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600)),
                            if ((a.pocName ?? '').isNotEmpty) ...[
                              const SizedBox(width: 8),
                              const Icon(Icons.person_rounded,
                                  color: Colors.white30, size: 11),
                              const SizedBox(width: 3),
                              Flexible(
                                child: Text(a.pocName!,
                                    style: const TextStyle(
                                        color: Colors.white38,
                                        fontSize: 11),
                                    overflow: TextOverflow.ellipsis),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        // Time + category
                        Row(
                          children: [
                            const Icon(Icons.access_time_rounded,
                                color: Colors.white24, size: 11),
                            const SizedBox(width: 3),
                            Text(_timeAgo(a.timestamp),
                                style: const TextStyle(
                                    color: Colors.white24, fontSize: 10)),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.05),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(theme.categoryLabel,
                                  style: const TextStyle(
                                      color: Colors.white30,
                                      fontSize: 9)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // Expand chevron + unread dot
                  Column(
                    children: [
                      if (!a.isRead)
                        Container(
                          width: 8, height: 8,
                          margin: const EdgeInsets.only(bottom: 6),
                          decoration: BoxDecoration(
                              color: color, shape: BoxShape.circle),
                        ),
                      Icon(
                        _expanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        color: Colors.white38,
                        size: 20,
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // ── Expanded detail ─────────────────────────────────────────────
            if (_expanded) ...[
              Divider(
                  color: color.withOpacity(0.15),
                  height: 1,
                  indent: 14,
                  endIndent: 14),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Message
                    Text(a.message,
                        style: GoogleFonts.poppins(
                            color: Colors.white70, fontSize: 13, height: 1.5)),
                    const SizedBox(height: 12),

                    // Detail chips row
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (a.speed != null)
                          _chip(Icons.speed_rounded,
                              '${a.speed!.toStringAsFixed(1)} km/h', color),
                        if ((a.pocContact ?? '').isNotEmpty)
                          _chip(Icons.phone_rounded, a.pocContact!, color),
                        if (a.latitude != null && a.longitude != null)
                          _chip(Icons.gps_fixed_rounded,
                              '${a.latitude!.toStringAsFixed(4)}, ${a.longitude!.toStringAsFixed(4)}',
                              color),
                        _chip(
                            Icons.access_time_rounded,
                            '${a.timestamp.day}/${a.timestamp.month}/${a.timestamp.year} '
                            '${a.timestamp.hour}:${a.timestamp.minute.toString().padLeft(2, '0')}',
                            Colors.white30),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Action buttons
                    Row(
                      children: [
                        Expanded(
                          child: _actionBtn(
                            icon:  Icons.my_location_rounded,
                            label: 'Live Track',
                            color: _accentBlue,
                            onTap: widget.onTrack,
                          ),
                        ),
                        const SizedBox(width: 8),
                        _squareBtn(
                          icon:  a.isAcknowledged
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked_rounded,
                          color: a.isAcknowledged
                              ? _statusGreen
                              : Colors.white38,
                          onTap: widget.onAck,
                          tooltip: a.isAcknowledged ? 'Acknowledged' : 'Acknowledge',
                        ),
                        const SizedBox(width: 8),
                        _squareBtn(
                          icon:  Icons.volume_up_rounded,
                          color: color,
                          onTap: widget.playSound,
                          tooltip: 'Replay Sound',
                        ),
                        const SizedBox(width: 8),
                        _squareBtn(
                          icon:  Icons.delete_outline_rounded,
                          color: Colors.white30,
                          onTap: widget.onDelete,
                          tooltip: 'Dismiss',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _chip(IconData icon, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 11),
          const SizedBox(width: 4),
          Text(label,
              style: TextStyle(
                  color: color, fontSize: 10, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  Widget _actionBtn({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: color.withOpacity(0.15),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.35)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 15),
            const SizedBox(width: 6),
            Text(label,
                style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  Widget _squareBtn({
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
    String? tooltip,
  }) {
    return Tooltip(
      message: tooltip ?? '',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: color.withOpacity(0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withOpacity(0.2)),
          ),
          child: Icon(icon, color: color, size: 18),
        ),
      ),
    );
  }

  String _timeAgo(DateTime dt) {
    final d = DateTime.now().difference(dt);
    if (d.inSeconds < 60)  return '${d.inSeconds}s ago';
    if (d.inMinutes < 60)  return '${d.inMinutes}m ago';
    if (d.inHours   < 24)  return '${d.inHours}h ago';
    return '${d.inDays}d ago';
  }
}