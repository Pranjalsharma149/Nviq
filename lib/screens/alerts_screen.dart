import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';

/// ==========================================
/// 1. COMPLETE FLEET ALERTS SYSTEM (FIXED)
/// ==========================================
enum AlertPriority { critical, high, medium, low }

enum AlertType {
  overspeed,
  powerCut,
  geofenceExit,
  geofenceEnter,
  unauthorizedMovement,
  ignitionOn,
  ignitionOff,
  harshBraking,
  harshAcceleration,
  lowFuel,
  lowBattery,
  gpsLost,
}

class AlertModel {
  final String id;
  final String vehicleId;
  final String vehicleName;
  final String vehicleReg;
  final String title;
  final String message;
  final AlertType type;
  final AlertPriority priority;
  final DateTime timestamp;
  final double? speed;
  final double? latitude;
  final double? longitude;
  bool isAcknowledged;
  bool isRead;

  AlertModel({
    required this.id,
    required this.vehicleId,
    required this.vehicleName,
    required this.vehicleReg,
    required this.title,
    required this.message,
    required this.type,
    required this.priority,
    required this.timestamp,
    this.speed,
    this.latitude,
    this.longitude,
    this.isAcknowledged = false,
    this.isRead = false,
  });

  factory AlertModel.fromJson(Map<String, dynamic> json) {
    try {
      return AlertModel(
        id: json['id']?.toString() ?? 'alert_${DateTime.now().millisecondsSinceEpoch}',
        vehicleId: json['vehicleId']?.toString() ?? '',
        vehicleName: json['vehicleName'] ?? 'Unknown Vehicle',
        vehicleReg: json['vehicleReg'] ?? '',
        title: json['title'] ?? 'Alert',
        message: json['message'] ?? '',
        type: _safeParseAlertType(json['type']),
        priority: _safeParseAlertPriority(json['priority']),
        timestamp: _safeParseTimestamp(json['timestamp']),
        speed: (json['speed'] as num?)?.toDouble(),
        latitude: (json['latitude'] as num?)?.toDouble(),
        longitude: (json['longitude'] as num?)?.toDouble(),
        isAcknowledged: json['isAcknowledged'] ?? false,
        isRead: json['isRead'] ?? false,
      );
    } catch (e) {
      debugPrint('AlertModel parse error: $e');
      return AlertModel(
        id: 'error_${DateTime.now().millisecondsSinceEpoch}',
        vehicleId: '',
        vehicleName: 'Parse Error',
        vehicleReg: '',
        title: 'Data Error',
        message: 'Failed to parse alert data',
        type: AlertType.lowFuel,
        priority: AlertPriority.low,
        timestamp: DateTime.now(),
      );
    }
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'vehicleId': vehicleId,
        'vehicleName': vehicleName,
        'vehicleReg': vehicleReg,
        'title': title,
        'message': message,
        'type': type.name,
        'priority': priority.name,
        'timestamp': timestamp.toIso8601String(),
        'speed': speed,
        'latitude': latitude,
        'longitude': longitude,
        'isAcknowledged': isAcknowledged,
        'isRead': isRead,
      };
}

// ✅ SAFE PARSERS
AlertType _safeParseAlertType(dynamic value) {
  if (value == null) return AlertType.lowFuel;
  final str = value.toString().toLowerCase();
  return AlertType.values.firstWhere(
    (e) => str.contains(e.name),
    orElse: () => AlertType.lowFuel,
  );
}

AlertPriority _safeParseAlertPriority(dynamic value) {
  if (value == null) return AlertPriority.low;
  final str = value.toString().toLowerCase();
  return AlertPriority.values.firstWhere(
    (e) => str.contains(e.name),
    orElse: () => AlertPriority.low,
  );
}

DateTime _safeParseTimestamp(dynamic value) {
  try {
    if (value == null) return DateTime.now();
    if (value is DateTime) return value;
    return DateTime.parse(value.toString());
  } catch (e) {
    return DateTime.now();
  }
}

/// ==========================================
/// 2. PRODUCTION ALERT THEME SYSTEM (FIXED)
/// ==========================================
class AlertTheme {
  final Color primary;
  final IconData materialIcon;
  final IconData lucideIcon;
  final String soundFile;

  const AlertTheme({
    required this.primary,
    required this.materialIcon,
    required this.lucideIcon,
    required this.soundFile,
  });

  static AlertTheme fromAlert(AlertModel alert) {
    switch (alert.type) {
      case AlertType.overspeed:
      case AlertType.powerCut:
      case AlertType.gpsLost:
        return AlertTheme(
          primary: Colors.redAccent,
          materialIcon: Icons.warning,
          lucideIcon: LucideIcons.zap,
          soundFile: 'notification_critical.mp3',
        );
      case AlertType.geofenceExit:
      case AlertType.unauthorizedMovement:
        return AlertTheme(
          primary: Colors.orangeAccent,
          materialIcon: Icons.security,
          lucideIcon: LucideIcons.shieldAlert,
          soundFile: 'notification_security.mp3',
        );
      case AlertType.ignitionOn:
      case AlertType.ignitionOff:
        return AlertTheme(
          primary: Colors.blueAccent,
          materialIcon: Icons.flash_on,
          lucideIcon: LucideIcons.zap,
          soundFile: 'notification_ignition.mp3',
        );
      case AlertType.harshBraking:
      case AlertType.harshAcceleration:
        return AlertTheme(
          primary: Colors.purpleAccent,
          materialIcon: Icons.speed,
          lucideIcon: LucideIcons.alertTriangle,
          soundFile: 'notification_harsh.mp3',
        );
      case AlertType.lowFuel:
      case AlertType.lowBattery:
        return AlertTheme(
          primary: Colors.amberAccent,
          materialIcon: Icons.battery_alert,
          lucideIcon: LucideIcons.alertCircle,
          soundFile: 'notification_low.mp3',
        );
      case AlertType.geofenceEnter:
        return AlertTheme(
          primary: Colors.greenAccent,
          materialIcon: Icons.check_circle,
          lucideIcon: LucideIcons.checkCircle2,
          soundFile: 'notification_ok.mp3',
        );
    }
  }
}

/// ==========================================
/// 3. API SERVICE STUB
/// ==========================================
class ApiService {
  static Future<List<dynamic>> fetchAlerts() async {
    // Replace URL with your actual backend endpoint
    // final response = await http.get(Uri.parse('YOUR_BACKEND_API_URL/alerts'));
    // if (response.statusCode == 200) return jsonDecode(response.body);
    return []; 
  }
}

/// ==========================================
/// 4. PRODUCTION ALERTS SCREEN (UI & OVERFLOW FIXED)
/// ==========================================
class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  final AudioPlayer _audioPlayer = AudioPlayer();
  List<AlertModel> _activeAlerts = [];
  bool _isLoading = true;
  Timer? _pollingTimer;

  @override
  void initState() {
    super.initState();
    _loadAlerts();
    _startAlertPolling();
  }

  @override
  void dispose() {
    _pollingTimer?.cancel();
    _audioPlayer.dispose();
    super.dispose();
  }

  Future<void> _loadAlerts() async {
    try {
      if (mounted) setState(() => _isLoading = true);

      final alerts = await ApiService.fetchAlerts();

      if (mounted) {
        setState(() {
          if (alerts.isNotEmpty) {
            _activeAlerts = List<AlertModel>.from(
                alerts.map((alert) => AlertModel.fromJson(alert as Map<String, dynamic>)));
          } else {
            _generateDemoAlerts(); // Fallback if API is empty
          }
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("API Error - Using demo alerts: $e");
      if (mounted) {
        _generateDemoAlerts();
        setState(() => _isLoading = false);
      }
    }
  }

  void _startAlertPolling() {
    _pollingTimer = Timer.periodic(const Duration(seconds: 10), (timer) {
      _checkForNewAlerts();
    });
  }

  Future<void> _checkForNewAlerts() async {
    try {
      final newAlertsData = await ApiService.fetchAlerts();
      if (newAlertsData.isEmpty) return;

      final newAlerts = List<AlertModel>.from(
          newAlertsData.map((alert) => AlertModel.fromJson(alert as Map<String, dynamic>)));

      if (mounted && newAlerts.isNotEmpty) {
        final freshAlerts =
            newAlerts.where((a) => !_activeAlerts.any((existing) => existing.id == a.id)).toList();

        if (freshAlerts.isNotEmpty) {
          setState(() {
            _activeAlerts.insertAll(0, freshAlerts);
          });
          for (var alert in freshAlerts) {
            _playAlertSound(alert);
          }
        }
      }
    } catch (e) {
      debugPrint("Alert polling error: $e");
    }
  }

  void _generateDemoAlerts() {
    _activeAlerts = [
      AlertModel(
        id: "ALERT_${DateTime.now().millisecondsSinceEpoch}",
        vehicleId: "TRK001",
        vehicleName: "Cargo Titan",
        vehicleReg: "DL12AB1234",
        title: "🚨 Overspeed Alert",
        message: "Speed 92 km/h exceeded 80 km/h limit on NH-19",
        type: AlertType.overspeed,
        priority: AlertPriority.critical,
        timestamp: DateTime.now().subtract(const Duration(minutes: 2)),
        speed: 92.5,
      ),
      AlertModel(
        id: "ALERT_IGN001",
        vehicleId: "BIKE002",
        vehicleName: "Swift Delivery",
        vehicleReg: "DL8CA5678",
        title: "Ignition ON",
        message: "Engine started at Tajganj Depot",
        type: AlertType.ignitionOn,
        priority: AlertPriority.medium,
        timestamp: DateTime.now().subtract(const Duration(minutes: 15)),
      ),
    ];
  }

  Future<void> _playAlertSound(AlertModel alert) async {
    final theme = AlertTheme.fromAlert(alert);
    try {
      await _audioPlayer.stop();
      // Assets must be in assets/sounds/filename.mp3
      await _audioPlayer.play(AssetSource('sounds/${theme.soundFile}'));
    } catch (e) {
      debugPrint("Audio Playback Error: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: _buildAppBar(),
      body: Column(
        children: [
          _buildStatsHeader(),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: Colors.blueAccent))
                : _activeAlerts.isEmpty
                    ? _buildEmptyState()
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: _activeAlerts.length,
                        itemBuilder: (context, index) {
                          return _buildAlertTile(_activeAlerts[index], index);
                        },
                      ),
          ),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: const Color(0xFF1E293B),
      elevation: 0,
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: const BoxDecoration(color: Colors.redAccent, shape: BoxShape.circle),
            child: const Icon(Icons.warning, color: Colors.white, size: 20),
          ),
          const SizedBox(width: 12),
          Text(
            "NETWORK ALERTS",
            style: GoogleFonts.orbitron(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
          ),
        ],
      ),
      actions: [
        IconButton(icon: const Icon(Icons.refresh, color: Colors.blueAccent), onPressed: _loadAlerts),
        IconButton(
          icon: const Icon(LucideIcons.checkCircle2, color: Colors.greenAccent),
          onPressed: () => setState(() => _activeAlerts.clear()),
        ),
      ],
    );
  }

  Widget _buildStatsHeader() {
    final criticalCount = _activeAlerts.where((a) => a.priority == AlertPriority.critical).length;
    final highCount = _activeAlerts.where((a) => a.priority == AlertPriority.high).length;

    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [Colors.blueAccent.withOpacity(0.1), Colors.purpleAccent.withOpacity(0.05)]),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: _statCard("ACTIVE", _activeAlerts.length.toString(), Colors.blueAccent, Icons.notifications)),
          Expanded(child: _statCard("CRITICAL", criticalCount.toString(), Colors.redAccent, Icons.priority_high)),
          Expanded(child: _statCard("HIGH", highCount.toString(), Colors.orangeAccent, Icons.warning)),
          Expanded(child: _statCard("HEALTH", "97%", Colors.greenAccent, Icons.health_and_safety)),
        ],
      ),
    );
  }

  Widget _statCard(String label, String value, Color color, IconData icon) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(height: 4),
        Text(value, style: GoogleFonts.orbitron(color: color, fontSize: 16, fontWeight: FontWeight.bold)),
        Text(label, style: GoogleFonts.poppins(color: Colors.white54, fontSize: 9), overflow: TextOverflow.ellipsis),
      ],
    );
  }

  Widget _buildAlertTile(AlertModel alert, int index) {
    final theme = AlertTheme.fromAlert(alert);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [theme.primary.withOpacity(0.1), const Color(0xFF1E293B)]),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.primary.withOpacity(0.3)),
      ),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        leading: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [theme.primary, theme.primary.withOpacity(0.5)]),
            shape: BoxShape.circle,
          ),
          child: Icon(theme.lucideIcon, color: Colors.white, size: 18),
        ),
        title: Text(alert.title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
        subtitle: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              const Icon(LucideIcons.mapPin, color: Colors.white54, size: 12),
              const SizedBox(width: 4),
              Text(alert.vehicleReg, style: const TextStyle(color: Colors.white60, fontSize: 11)),
              const SizedBox(width: 8),
              Text("${alert.timestamp.hour}:${alert.timestamp.minute.toString().padLeft(2, '0')}", 
                   style: const TextStyle(color: Colors.white38, fontSize: 11)),
            ],
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          const Divider(color: Colors.white12),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(alert.message, style: const TextStyle(color: Colors.white70, fontSize: 13)),
          ),
          if (alert.speed != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: Colors.white.withOpacity(0.05), borderRadius: BorderRadius.circular(8)),
              child: Row(
                children: [
                  const Icon(Icons.speed, color: Colors.cyan, size: 16),
                  const SizedBox(width: 8),
                  Text("Speed: ${alert.speed!.toStringAsFixed(1)} km/h", 
                       style: const TextStyle(color: Colors.white, fontSize: 12)),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.blueAccent, 
                         padding: const EdgeInsets.symmetric(vertical: 8)),
                  onPressed: () {},
                  icon: const Icon(Icons.map, size: 14),
                  label: const Text("LIVE TRACK", style: TextStyle(fontSize: 11)),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(alert.isAcknowledged ? Icons.check_circle : Icons.radio_button_unchecked, color: Colors.white, size: 20),
                onPressed: () => setState(() => alert.isAcknowledged = !alert.isAcknowledged),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.delete_outline, color: Colors.white54, size: 20),
                onPressed: () => setState(() => _activeAlerts.removeAt(index)),
              ),
            ],
          ),
        ],
      ),
    ).animate().slideX(begin: 0.2).fadeIn(delay: (index * 50).ms);
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(color: Colors.greenAccent.withOpacity(0.1), shape: BoxShape.circle),
            child: const Icon(LucideIcons.shieldCheck, color: Colors.greenAccent, size: 48),
          ),
          const SizedBox(height: 16),
          Text("Network Secured", style: GoogleFonts.orbitron(color: Colors.white, fontSize: 18)),
          const Text("No active alerts detected", style: TextStyle(color: Colors.white54, fontSize: 12)),
        ],
      ),
    );
  }
}