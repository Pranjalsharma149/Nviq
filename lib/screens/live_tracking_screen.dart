import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../models/vehicle_model.dart';
import '../providers/fleet_provider.dart';
import '../services/socket_service.dart';
import 'alerts_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// THEME CONSTANTS — unified with dashboard
// ─────────────────────────────────────────────────────────────────────────────
const _bgDark      = Color(0xff08080c);
const _cardDark    = Color(0xff12121e);
const _accentBlue  = Color(0xff3b82f6);
const _statusGreen = Color(0xff10b981);
const _surface     = Color(0xff1a1a2e);

// ─────────────────────────────────────────────────────────────────────────────
// LIVE TRACKING SCREEN
// ─────────────────────────────────────────────────────────────────────────────
class LiveTrackingScreen extends StatefulWidget {
  final String? selectedVehicleId;
  final List<VehicleModel> vehicles;

  const LiveTrackingScreen({
    super.key,
    this.selectedVehicleId,
    this.vehicles = const [],
  });

  @override
  State<LiveTrackingScreen> createState() => _LiveTrackingScreenState();
}

class _LiveTrackingScreenState extends State<LiveTrackingScreen>
    with TickerProviderStateMixin {
  // ── Map ───────────────────────────────────────────────────────────────────
  final Completer<GoogleMapController> _mapCompleter = Completer();
  GoogleMapController? _mapController;

  // ── State ─────────────────────────────────────────────────────────────────
  String? _activeId;
  late List<VehicleModel> _vehicles;

  // Real-time positions & rotations keyed by vehicle id
  final Map<String, LatLng>   _positions  = {};
  final Map<String, double>   _rotations  = {};
  final Map<String, double>   _speeds     = {};
  final Map<String, String>   _statuses   = {};
  final Map<String, DateTime> _lastSeen   = {};

  // Map marker bitmaps keyed by vehicle type
  final Map<String, BitmapDescriptor> _icons = {};

  // Panel state
  bool _panelExpanded = true;

  // Drive-time simulation timer (replace with real backend data)
  Timer? _driveTimer;
  final Map<String, Duration> _driveDurations = {};

  // ── Animation controllers ─────────────────────────────────────────────────
  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _activeId  = widget.selectedVehicleId;
    _vehicles  = List<VehicleModel>.from(widget.vehicles);

    // Seed initial state from model
    for (final v in _vehicles) {
      _positions[v.id]  = LatLng(v.lat, v.lng);
      _rotations[v.id]  = v.heading;
      _speeds[v.id]     = v.speed;
      _statuses[v.id]   = v.status;
      _lastSeen[v.id]   = v.lastUpdate;
      _driveDurations[v.id] = Duration.zero;
    }

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);

    _loadIcons();
    _initRealTime();
    _startDriveTimer();
  }

  // ── Real-time socket integration ──────────────────────────────────────────
  void _initRealTime() {
    final socket = SocketService();

    socket.socket.on('vehicleMovement', (data) {
      if (!mounted) return;
      final id      = data['vehicleId']?.toString() ?? '';
      final lat     = (data['lat'] as num?)?.toDouble();
      final lng     = (data['lng'] as num?)?.toDouble();
      final heading = (data['heading'] as num?)?.toDouble() ?? 0.0;
      final speed   = (data['speed']   as num?)?.toDouble() ?? 0.0;
      final status  = data['status']?.toString() ?? 'moving';

      if (lat == null || lng == null) return;

      setState(() {
        _positions[id] = LatLng(lat, lng);
        _rotations[id] = heading;
        _speeds[id]    = speed;
        _statuses[id]  = status;
        _lastSeen[id]  = DateTime.now();

        // Update model in list
        final idx = _vehicles.indexWhere((v) => v.id == id);
        if (idx != -1) {
          _vehicles[idx] = _vehicles[idx].copyWith(
            lat: lat, lng: lng,
            speed: speed, heading: heading,
            status: status, isLive: true,
          );
        }
      });

      // Auto-pan camera if watching this vehicle
      if (id == _activeId) {
        _mapController?.animateCamera(
          CameraUpdate.newLatLng(LatLng(lat, lng)),
        );
      }
    });

    // Load from provider if no vehicles passed
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final fleet = Provider.of<FleetProvider>(context, listen: false);
      if (_vehicles.isEmpty && fleet.vehicles.isNotEmpty) {
        setState(() {
          _vehicles = List<VehicleModel>.from(fleet.vehicles);
          _activeId ??= _vehicles.first.id;
          for (final v in _vehicles) {
            _positions[v.id] = LatLng(v.lat, v.lng);
            _rotations[v.id] = v.heading;
            _speeds[v.id]    = v.speed;
            _statuses[v.id]  = v.status;
            _lastSeen[v.id]  = v.lastUpdate;
          }
        });
      }
    });
  }

  void _startDriveTimer() {
    _driveTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        for (final v in _vehicles) {
          final s = _statuses[v.id] ?? v.status;
          if (s == 'moving' || s == 'running') {
            _driveDurations[v.id] =
                (_driveDurations[v.id] ?? Duration.zero) +
                    const Duration(seconds: 1);
          }
        }
      });
    });
  }

  // ── Map icons — colored circle per vehicle type ───────────────────────────
  Future<void> _loadIcons() async {
    final types = {
      'car':       (const Color(0xff3b82f6), '🚗'),
      'truck':     (const Color(0xfff59e0b), '🚛'),
      'bike':      (const Color(0xff10b981), '🏍'),
      'auto':      (const Color(0xffa855f7), '🛺'),
      'bus':       (const Color(0xffef4444), '🚌'),
      'van':       (const Color(0xff06b6d4), '🚐'),
      'ambulance': (const Color(0xffff4d4d), '🚑'),
      'tractor':   (const Color(0xff84cc16), '🚜'),
    };

    for (final entry in types.entries) {
      _icons[entry.key] = await _drawIcon(entry.value.$1, entry.value.$2);
    }
    if (mounted) setState(() {});
  }

  Future<BitmapDescriptor> _drawIcon(Color color, String emoji) async {
    const sz = 140;
    final rec    = ui.PictureRecorder();
    final canvas = Canvas(rec);

    // Outer glow
    canvas.drawCircle(
      const Offset(sz / 2, sz / 2),
      sz * 0.46,
      Paint()
        ..color = color.withOpacity(0.25)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );
    // Filled circle
    canvas.drawCircle(
      const Offset(sz / 2, sz / 2),
      sz * 0.36,
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(sz * 0.4, sz * 0.35),
          sz * 0.36,
          [color, color.withOpacity(0.6)],
        ),
    );
    // White ring
    canvas.drawCircle(
      const Offset(sz / 2, sz / 2),
      sz * 0.36,
      Paint()
        ..color = Colors.white.withOpacity(0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );

    // Direction arrow (top)
    final arrowPath = Path()
      ..moveTo(sz * 0.5, sz * 0.08)
      ..lineTo(sz * 0.42, sz * 0.22)
      ..lineTo(sz * 0.58, sz * 0.22)
      ..close();
    canvas.drawPath(arrowPath, Paint()..color = Colors.white.withOpacity(0.8));

    final pic   = rec.endRecording();
    final img   = await pic.toImage(sz, sz);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return BitmapDescriptor.fromBytes(bytes!.buffer.asUint8List());
  }

  // ── Build ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    if (_vehicles.isEmpty) {
      return Scaffold(
        backgroundColor: _bgDark,
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(color: _accentBlue),
              const SizedBox(height: 16),
              Text('Connecting to fleet…',
                  style: GoogleFonts.poppins(color: Colors.white54)),
            ],
          ),
        ),
      );
    }

    final active = _vehicles.firstWhere(
      (v) => v.id == _activeId,
      orElse: () => _vehicles.first,
    );

    return Scaffold(
      backgroundColor: _bgDark,
      body: Stack(
        children: [
          // ── Google Map ───────────────────────────────────────────────────
          GoogleMap(
            initialCameraPosition: CameraPosition(
              target: LatLng(active.lat, active.lng),
              zoom: 15.5,
              tilt: 30,
            ),
            onMapCreated: (ctrl) {
              _mapCompleter.complete(ctrl);
              _mapController = ctrl;
              _applyDarkMapStyle(ctrl);
            },
            markers: _buildMarkers(),
            myLocationEnabled: false,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            compassEnabled: false,
            buildingsEnabled: true,
            trafficEnabled: true,
          ),

          // ── Top bar ──────────────────────────────────────────────────────
          _buildTopBar(),

          // ── Right sidebar — vehicle selector ─────────────────────────────
          _buildVehicleSidebar(),

          // ── Left overlay — live stats ─────────────────────────────────────
          _buildLiveStats(),

          // ── Bottom panel — active vehicle detail ──────────────────────────
          _buildBottomPanel(active),
        ],
      ),
    );
  }

  // ── TOP BAR ───────────────────────────────────────────────────────────────
  Widget _buildTopBar() {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Container(
        padding: EdgeInsets.only(
          top: MediaQuery.of(context).padding.top + 8,
          bottom: 16,
          left: 16,
          right: 16,
        ),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_bgDark.withOpacity(0.95), Colors.transparent],
          ),
        ),
        child: Row(
          children: [
            _iconBtn(Icons.arrow_back_ios_new_rounded, () => Navigator.pop(context)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'NVIQ Live Tracking',
                    style: GoogleFonts.poppins(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Row(
                    children: [
                      AnimatedBuilder(
                        animation: _pulseController,
                        builder: (_, __) => Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: _statusGreen.withOpacity(
                                0.4 + 0.6 * _pulseController.value),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${_vehicles.where((v) => (_statuses[v.id] ?? v.status) == 'moving').length} moving · '
                        '${_vehicles.length} total',
                        style: GoogleFonts.poppins(
                            color: _statusGreen, fontSize: 11),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            // Center-all button
            _iconBtn(Icons.center_focus_strong_rounded, _centerAllVehicles),
            const SizedBox(width: 8),
            // Alerts button
            Consumer<FleetProvider>(
              builder: (_, fleet, __) => Stack(
                clipBehavior: Clip.none,
                children: [
                  _iconBtn(Icons.notifications_active_rounded, () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const AlertsScreen()),
                    );
                  }),
                  if (fleet.alertCount > 0)
                    Positioned(
                      right: -4,
                      top: -4,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                            color: Colors.red, shape: BoxShape.circle),
                        child: Text('${fleet.alertCount}',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9,
                                fontWeight: FontWeight.bold)),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ).animate().fadeIn(duration: 400.ms);
  }

  Widget _iconBtn(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white12),
        ),
        child: Icon(icon, color: Colors.white, size: 20),
      ),
    );
  }

  // ── VEHICLE SIDEBAR ───────────────────────────────────────────────────────
  Widget _buildVehicleSidebar() {
    return Positioned(
      right: 14,
      top: 120,
      bottom: _panelExpanded ? 320 : 120,
      child: Container(
        width: 58,
        decoration: BoxDecoration(
          color: _cardDark.withOpacity(0.9),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white10),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: _vehicles.length,
            separatorBuilder: (_, __) =>
                const Divider(height: 1, color: Colors.white10),
            itemBuilder: (_, i) {
              final v          = _vehicles[i];
              final isSelected = v.id == _activeId;
              final vColor     = v.vehicleColor;
              final status     = _statuses[v.id] ?? v.status;
              final isMoving   = status == 'moving' || status == 'running';

              return GestureDetector(
                onTap: () => _selectVehicle(v),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? vColor.withOpacity(0.18)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isSelected ? vColor.withOpacity(0.5) : Colors.transparent,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Stack(
                        alignment: Alignment.topRight,
                        children: [
                          Icon(v.vehicleIcon,
                              color: isSelected ? vColor : Colors.white38,
                              size: 22),
                          if (isMoving)
                            AnimatedBuilder(
                              animation: _pulseController,
                              builder: (_, __) => Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: _statusGreen.withOpacity(
                                      0.5 + 0.5 * _pulseController.value),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                      color: _cardDark, width: 1.5),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        v.vehicleReg?.split('').take(6).join('') ??
                            v.type.toUpperCase().substring(0, 2),
                        style: TextStyle(
                          color: isSelected ? vColor : Colors.white38,
                          fontSize: 8,
                          fontWeight: FontWeight.w600,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ).animate().slideX(begin: 1, end: 0, duration: 500.ms, curve: Curves.easeOutCubic);
  }

  // ── LIVE STATS OVERLAY ─────────────────────────────────────────────────────
  Widget _buildLiveStats() {
    return Positioned(
      left: 14,
      bottom: _panelExpanded ? 330 : 130,
      child: Consumer<FleetProvider>(
        builder: (_, fleet, __) {
          final moving  = _vehicles.where((v) => (_statuses[v.id] ?? v.status) == 'moving').length;
          final idle    = _vehicles.where((v) => (_statuses[v.id] ?? v.status) == 'idle').length;
          final parked  = _vehicles.where((v) => (_statuses[v.id] ?? v.status) == 'parked').length;
          final offline = _vehicles.where((v) => !v.isOnline).length;

          return Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _cardDark.withOpacity(0.88),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _statRow('Moving',  '$moving',  _statusGreen),
                const SizedBox(height: 6),
                _statRow('Idle',    '$idle',    Colors.orangeAccent),
                const SizedBox(height: 6),
                _statRow('Parked',  '$parked',  Colors.blueAccent),
                const SizedBox(height: 6),
                _statRow('Offline', '$offline', Colors.white30),
              ],
            ),
          );
        },
      ),
    ).animate().slideX(begin: -1, end: 0, duration: 500.ms, curve: Curves.easeOutCubic);
  }

  Widget _statRow(String label, String val, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8, height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Text(label,
            style: const TextStyle(color: Colors.white38, fontSize: 10)),
        const SizedBox(width: 5),
        Text(val,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.bold)),
      ],
    );
  }

  // ── BOTTOM PANEL ───────────────────────────────────────────────────────────
  Widget _buildBottomPanel(VehicleModel v) {
    final speed    = _speeds[v.id]    ?? v.speed;
    final status   = _statuses[v.id]  ?? v.status;
    final lastSeen = _lastSeen[v.id]  ?? v.lastUpdate;
    final duration = _driveDurations[v.id] ?? Duration.zero;
    final vColor   = v.vehicleColor;

    final isMoving = status == 'moving' || status == 'running';
    final isIdle   = status == 'idle';
    final isParked = status == 'parked' || status == 'stopped';

    final statusColor = isMoving ? _statusGreen
        : isIdle   ? Colors.orangeAccent
        : isParked ? Colors.blueAccent
        : Colors.white38;
    final statusLabel = isMoving ? 'MOVING'
        : isIdle   ? 'IDLE'
        : isParked ? 'PARKED'
        : 'OFFLINE';

    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: GestureDetector(
        onVerticalDragEnd: (d) {
          if (d.primaryVelocity! < -200) setState(() => _panelExpanded = true);
          if (d.primaryVelocity! > 200)  setState(() => _panelExpanded = false);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 30),
          decoration: BoxDecoration(
            color: _cardDark,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(color: vColor.withOpacity(0.25)),
            boxShadow: [
              BoxShadow(
                color: vColor.withOpacity(0.12),
                blurRadius: 30,
                offset: const Offset(0, -8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag handle
              GestureDetector(
                onTap: () => setState(() => _panelExpanded = !_panelExpanded),
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: Colors.white12,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),

              // ── Vehicle identity row ─────────────────────────────────────
              Row(
                children: [
                  // Type icon
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: vColor.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: vColor.withOpacity(0.35)),
                    ),
                    child: Icon(v.vehicleIcon, color: vColor, size: 28),
                  ),
                  const SizedBox(width: 14),

                  // Reg + driver
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          v.vehicleReg ?? v.name,
                          style: GoogleFonts.poppins(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.5,
                          ),
                        ),
                        Row(
                          children: [
                            Icon(Icons.person_rounded,
                                color: vColor, size: 13),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                v.pocName ?? 'No Driver Assigned',
                                style: GoogleFonts.poppins(
                                    color: vColor, fontSize: 12),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        if ((v.pocContact ?? '').isNotEmpty)
                          Row(
                            children: [
                              const Icon(Icons.phone_rounded,
                                  color: Colors.white30, size: 12),
                              const SizedBox(width: 4),
                              Text(v.pocContact!,
                                  style: GoogleFonts.poppins(
                                      color: Colors.white30, fontSize: 11)),
                            ],
                          ),
                      ],
                    ),
                  ),

                  // Speed gauge
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        speed.toStringAsFixed(0),
                        style: GoogleFonts.orbitron(
                          color: isMoving ? _statusGreen : Colors.white30,
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text('km/h',
                          style: const TextStyle(
                              color: Colors.white38, fontSize: 10)),
                    ],
                  ),
                ],
              ),

              const SizedBox(height: 14),

              // ── Status pill ──────────────────────────────────────────────
              Row(
                children: [
                  AnimatedBuilder(
                    animation: _pulseController,
                    builder: (_, __) => Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(
                        color: statusColor.withOpacity(
                            isMoving
                                ? 0.1 + 0.08 * _pulseController.value
                                : 0.1),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: statusColor.withOpacity(0.4)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: statusColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            statusLabel,
                            style: TextStyle(
                              color: statusColor,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    v.vehicleTypeLabel,
                    style: GoogleFonts.poppins(
                        color: Colors.white38, fontSize: 11),
                  ),
                  const Spacer(),
                  Text(
                    'Updated ${_timeAgo(lastSeen)}',
                    style: GoogleFonts.poppins(
                        color: Colors.white24, fontSize: 10),
                  ),
                ],
              ),

              // ── Expanded detail stats ────────────────────────────────────
              if (_panelExpanded) ...[
                const SizedBox(height: 16),
                const Divider(color: Colors.white10, height: 1),
                const SizedBox(height: 16),

                // Row 1: Fuel, Battery, GPS signal
                Row(
                  children: [
                    Expanded(
                      child: _detailTile(
                        icon: Icons.local_gas_station_rounded,
                        color: v.fuel < 20
                            ? Colors.redAccent
                            : Colors.orangeAccent,
                        label: 'Fuel',
                        value: '${v.fuel.toStringAsFixed(0)}%',
                        subValue: v.fuel < 20 ? 'LOW' : 'OK',
                      ),
                    ),
                    _vDivider(),
                    Expanded(
                      child: _detailTile(
                        icon: Icons.battery_charging_full_rounded,
                        color: (v.batteryLevel ?? 85) < 20
                            ? Colors.redAccent
                            : _accentBlue,
                        label: 'Battery',
                        value: '${(v.batteryLevel ?? 85).toStringAsFixed(0)}%',
                        subValue: (v.batteryLevel ?? 85) < 20 ? 'LOW' : 'OK',
                      ),
                    ),
                    _vDivider(),
                    Expanded(
                      child: _detailTile(
                        icon: Icons.gps_fixed_rounded,
                        color: (v.gpsSignal ?? true) ? _statusGreen : Colors.red,
                        label: 'GPS',
                        value: (v.gpsSignal ?? true) ? 'Strong' : 'Weak',
                        subValue: (v.gpsSignal ?? true) ? 'Fixed' : 'Lost',
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                // Row 2: Drive time, Distance (estimate), Heading
                Row(
                  children: [
                    Expanded(
                      child: _detailTile(
                        icon: Icons.timer_rounded,
                        color: vColor,
                        label: 'Drive Time',
                        value: _formatDuration(duration),
                        subValue: 'Today',
                      ),
                    ),
                    _vDivider(),
                    Expanded(
                      child: _detailTile(
                        icon: Icons.route_rounded,
                        color: vColor,
                        label: 'Distance',
                        value: '${((duration.inSeconds * speed) / 3600).toStringAsFixed(1)} km',
                        subValue: 'Est. today',
                      ),
                    ),
                    _vDivider(),
                    Expanded(
                      child: _detailTile(
                        icon: Icons.explore_rounded,
                        color: vColor,
                        label: 'Heading',
                        value: _headingLabel(_rotations[v.id] ?? v.heading),
                        subValue: '${(_rotations[v.id] ?? v.heading).toStringAsFixed(0)}°',
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 14),

                // Location row
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.04),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.location_on_rounded,
                          color: vColor, size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          v.location ?? 'Location unavailable',
                          style: GoogleFonts.poppins(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      GestureDetector(
                        onTap: () => _focusVehicle(v),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: vColor.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            'Focus',
                            style: TextStyle(
                                color: vColor,
                                fontSize: 11,
                                fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ).animate().slideY(begin: 1, end: 0, duration: 600.ms, curve: Curves.easeOutCubic),
    );
  }

  Widget _detailTile({
    required IconData icon,
    required Color color,
    required String label,
    required String value,
    required String subValue,
  }) {
    return Column(
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(height: 5),
        Text(value,
            style: GoogleFonts.poppins(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.bold)),
        Text(label,
            style: const TextStyle(color: Colors.white38, fontSize: 9)),
        Container(
          margin: const EdgeInsets.only(top: 3),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(
            color: color.withOpacity(0.12),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(subValue,
              style: TextStyle(
                  color: color,
                  fontSize: 8,
                  fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }

  Widget _vDivider() => Container(
        width: 1,
        height: 48,
        color: Colors.white10,
        margin: const EdgeInsets.symmetric(horizontal: 4),
      );

  // ── MAP MARKERS ────────────────────────────────────────────────────────────
  Set<Marker> _buildMarkers() {
    return _vehicles.map((v) {
      final pos    = _positions[v.id] ?? LatLng(v.lat, v.lng);
      final rot    = _rotations[v.id] ?? v.heading;
      final icon   = _icons[v.type] ?? BitmapDescriptor.defaultMarkerWithHue(
        v.type == 'truck'     ? BitmapDescriptor.hueOrange  :
        v.type == 'bike'      ? BitmapDescriptor.hueGreen   :
        v.type == 'auto'      ? BitmapDescriptor.hueViolet  :
        v.type == 'bus'       ? BitmapDescriptor.hueRed     :
        v.type == 'van'       ? BitmapDescriptor.hueCyan    :
        v.type == 'ambulance' ? BitmapDescriptor.hueRed     :
        v.type == 'tractor'   ? BitmapDescriptor.hueYellow  :
                                BitmapDescriptor.hueBlue,
      );

      return Marker(
        markerId: MarkerId(v.id),
        position: pos,
        rotation: rot,
        icon: icon,
        anchor: const Offset(0.5, 0.5),
        zIndex: v.id == _activeId ? 2 : 1,
        onTap: () => _selectVehicle(v),
        infoWindow: InfoWindow(
          title: v.vehicleReg ?? v.name,
          snippet: '${_speeds[v.id]?.toStringAsFixed(0) ?? '0'} km/h · ${v.pocName ?? ''}',
        ),
      );
    }).toSet();
  }

  // ── ACTIONS ────────────────────────────────────────────────────────────────
  void _selectVehicle(VehicleModel v) {
    setState(() => _activeId = v.id);
    _focusVehicle(v);
  }

  void _focusVehicle(VehicleModel v) {
    final pos = _positions[v.id] ?? LatLng(v.lat, v.lng);
    _mapController?.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(target: pos, zoom: 16, tilt: 40),
      ),
    );
  }

  void _centerAllVehicles() {
    if (_vehicles.isEmpty) return;
    double minLat = 90, maxLat = -90, minLng = 180, maxLng = -180;
    for (final v in _vehicles) {
      final pos = _positions[v.id] ?? LatLng(v.lat, v.lng);
      minLat = minLat < pos.latitude  ? minLat : pos.latitude;
      maxLat = maxLat > pos.latitude  ? maxLat : pos.latitude;
      minLng = minLng < pos.longitude ? minLng : pos.longitude;
      maxLng = maxLng > pos.longitude ? maxLng : pos.longitude;
    }
    _mapController?.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat - 0.01, minLng - 0.01),
          northeast: LatLng(maxLat + 0.01, maxLng + 0.01),
        ),
        80,
      ),
    );
  }

  // ── DARK MAP STYLE ─────────────────────────────────────────────────────────
  void _applyDarkMapStyle(GoogleMapController ctrl) {
    ctrl.setMapStyle('''[
      {"elementType":"geometry","stylers":[{"color":"#0f0f1a"}]},
      {"elementType":"labels.text.fill","stylers":[{"color":"#8ec3b9"}]},
      {"elementType":"labels.text.stroke","stylers":[{"color":"#1a3646"}]},
      {"featureType":"road","elementType":"geometry","stylers":[{"color":"#1d2c4d"}]},
      {"featureType":"road","elementType":"geometry.stroke","stylers":[{"color":"#255763"}]},
      {"featureType":"road","elementType":"labels.text.fill","stylers":[{"color":"#51d1f6"}]},
      {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#2c6675"}]},
      {"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"color":"#255763"}]},
      {"featureType":"road.highway","elementType":"labels.text.fill","stylers":[{"color":"#b0d5ce"}]},
      {"featureType":"water","elementType":"geometry","stylers":[{"color":"#0e1626"}]},
      {"featureType":"water","elementType":"labels.text.fill","stylers":[{"color":"#4e6d70"}]},
      {"featureType":"poi","elementType":"geometry","stylers":[{"color":"#1a1a2e"}]},
      {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#0e1f0e"}]},
      {"featureType":"transit","elementType":"geometry","stylers":[{"color":"#2f3948"}]},
      {"featureType":"administrative","elementType":"geometry","stylers":[{"color":"#1d2135"}]},
      {"featureType":"administrative.country","elementType":"labels.text.fill","stylers":[{"color":"#9da5b3"}]},
      {"featureType":"administrative.locality","elementType":"labels.text.fill","stylers":[{"color":"#c4c8cc"}]}
    ]''');
  }

  // ── UTILITIES ──────────────────────────────────────────────────────────────
  String _timeAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 10)  return 'just now';
    if (diff.inSeconds < 60)  return '${diff.inSeconds}s ago';
    if (diff.inMinutes < 60)  return '${diff.inMinutes}m ago';
    return '${diff.inHours}h ago';
  }

  String _formatDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '${h}h ${m}m' : '${m}m ${s}s';
  }

  String _headingLabel(double deg) {
    const dirs = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW', 'N'];
    return dirs[((deg % 360) / 45).round()];
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _driveTimer?.cancel();
    super.dispose();
  }
}