// lib/screens/geofence_screen.dart
// =============================================================================
// NVIQ Geofence Manager Screen — v2 (Full Light/Dark Theme Support)
//
// ✅ CHANGES vs v1:
//   - All hardcoded palette constants (_bgDark, _cardDark, _cardMid) removed
//   - AppColors.of(context) used throughout for bg, card, cardMid, border,
//     textPrimary, textSub, textMuted, accent, accentGlow
//   - Status/geofence colors (_statusGreen, _statusOrange, _statusRed,
//     _geofenceColor, _accentPurple) kept hardcoded — they represent
//     geofence states, not theme colors
//   - Map style switches between dark (Clear Night) and light (Clean Day)
//     automatically based on c.isDark
//   - All panels, dialogs, sliders, inputs, cards fully themed
//   - AppColors imported and used correctly
// =============================================================================

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../models/geofence_model.dart';
import '../providers/app_settings_provider.dart';
import '../providers/fleet_provider.dart';

// ─────────────────────────────────────────────────────────────────────────────
// STATUS / GEOFENCE COLOURS  (never change with theme — represent state)
// ─────────────────────────────────────────────────────────────────────────────
const _kGeofenceColor = Color(0xff4f8ef7);
const _kPurple        = Color(0xff7c5ff5);
const _kGreen         = Color(0xff00e5a0);
const _kOrange        = Color(0xffffb547);
const _kRed           = Color(0xffff4f6a);

// ─────────────────────────────────────────────────────────────────────────────
// MAP STYLES
// ─────────────────────────────────────────────────────────────────────────────
const _kDarkMapStyle = '''[
  {"elementType":"geometry","stylers":[{"color":"#0d0d1a"}]},
  {"elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#8fa8d0"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#080814","weight":3}]},
  {"featureType":"administrative","elementType":"geometry","stylers":[{"color":"#1a1a30"}]},
  {"featureType":"landscape","elementType":"geometry","stylers":[{"color":"#0d0d1c"}]},
  {"featureType":"poi","elementType":"geometry","stylers":[{"color":"#121225"}]},
  {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#0a1a10"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#1e2850"}]},
  {"featureType":"road.arterial","elementType":"geometry","stylers":[{"color":"#253060"}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#1a4090"}]},
  {"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"color":"#2a60c8","weight":2}]},
  {"featureType":"road.highway","elementType":"labels.text.fill","stylers":[{"color":"#ddeeff"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#04091a"}]},
  {"featureType":"water","elementType":"labels.text.fill","stylers":[{"color":"#2a5080"}]}
]''';

const _kLightMapStyle = '''[
  {"elementType":"geometry","stylers":[{"color":"#f5f5f5"}]},
  {"elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#616161"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#f5f5f5"}]},
  {"featureType":"administrative.land_parcel","elementType":"labels.text.fill","stylers":[{"color":"#bdbdbd"}]},
  {"featureType":"poi","elementType":"geometry","stylers":[{"color":"#eeeeee"}]},
  {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#e5f5e5"}]},
  {"featureType":"poi.park","elementType":"labels.text.fill","stylers":[{"color":"#9e9e9e"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#ffffff"}]},
  {"featureType":"road.arterial","elementType":"labels.text.fill","stylers":[{"color":"#757575"}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#dadada"}]},
  {"featureType":"road.highway","elementType":"labels.text.fill","stylers":[{"color":"#616161"}]},
  {"featureType":"road.local","elementType":"labels.text.fill","stylers":[{"color":"#9e9e9e"}]},
  {"featureType":"transit.line","elementType":"geometry","stylers":[{"color":"#e5e5e5"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#c9e9f6"}]},
  {"featureType":"water","elementType":"labels.text.fill","stylers":[{"color":"#9e9e9e"}]}
]''';

// =============================================================================
// SCREEN WIDGET
// =============================================================================
class GeofenceScreen extends StatefulWidget {
  final String vehicleId;
  final String vehicleName;
  final LatLng currentPosition;

  const GeofenceScreen({
    super.key,
    required this.vehicleId,
    required this.vehicleName,
    required this.currentPosition, required LatLng initialMapCenter, required double initialZoom, required Null Function(GeofenceModel fence) onGeofenceSaved,
  });

  @override
  State<GeofenceScreen> createState() => _GeofenceScreenState();
}

class _GeofenceScreenState extends State<GeofenceScreen>
    with TickerProviderStateMixin {

  // ── Map ────────────────────────────────────────────────────────────────────
  GoogleMapController? _mapCtrl;
  bool _mapReady   = false;
  bool _isDarkMap  = true; // tracks last applied map style

  // ── Creation state ─────────────────────────────────────────────────────────
  bool   _creating      = false;
  LatLng? _pickedCenter;
  double  _radiusMeters = 200.0;
  GeofenceAlertType _alertType = GeofenceAlertType.both;
  final TextEditingController _nameCtrl = TextEditingController();

  // ── Animation ──────────────────────────────────────────────────────────────
  late AnimationController _pulseCtrl;
  late AnimationController _glowCtrl;

  // ── Geofences from provider ────────────────────────────────────────────────
  List<GeofenceModel> _geofences = [];

  // ── Preview center pin icon ────────────────────────────────────────────────
  BitmapDescriptor? _centerPinIcon;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
        vsync: this, duration: const Duration(seconds: 2))
      ..repeat(reverse: true);
    _glowCtrl = AnimationController(
        vsync: this, duration: const Duration(seconds: 3))
      ..repeat(reverse: true);
    _buildCenterPin().then((d) {
      if (mounted) setState(() => _centerPinIcon = d);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadGeofences());
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _glowCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  // ── Apply map style when theme changes ────────────────────────────────────
  void _applyMapStyle(bool isDark) {
    if (_mapCtrl == null) return;
    if (_isDarkMap == isDark) return; // already applied
    _isDarkMap = isDark;
    _mapCtrl!.setMapStyle(isDark ? _kDarkMapStyle : _kLightMapStyle);
  }

  // ── Load geofences ─────────────────────────────────────────────────────────
  void _loadGeofences() {
    final fleet = context.read<FleetProvider>();
    setState(() {
      _geofences = fleet.geofences
          .where((g) =>
              g.vehicleId == widget.vehicleId || g.vehicleId == 'all')
          .toList();
    });
  }

  // ── Build center pin icon ──────────────────────────────────────────────────
  Future<BitmapDescriptor> _buildCenterPin() async {
    const sz = 48.0;
    const cx  = sz / 2;
    final rec    = ui.PictureRecorder();
    final canvas = Canvas(rec);

    canvas.drawCircle(
        Offset(cx, cx), sz * 0.46,
        Paint()
          ..color      = _kGeofenceColor.withOpacity(0.30)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));
    canvas.drawCircle(Offset(cx, cx), sz * 0.37,
        Paint()..color = _kGeofenceColor);
    canvas.drawCircle(
        Offset(cx, cx), sz * 0.37,
        Paint()
          ..color       = Colors.white.withOpacity(0.30)
          ..style       = PaintingStyle.stroke
          ..strokeWidth = 2);
    canvas.drawCircle(
        Offset(cx, cx), sz * 0.15,
        Paint()..color = Colors.white.withOpacity(0.90));

    final img   = await rec.endRecording().toImage(sz.toInt(), sz.toInt());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return BitmapDescriptor.fromBytes(bytes!.buffer.asUint8List());
  }

  // ── Map circles ───────────────────────────────────────────────────────────
  Set<Circle> get _circles {
    final result = <Circle>{};

    for (final gf in _geofences) {
      final isTriggered = gf.status == GeofenceStatus.triggered;
      final color       = isTriggered ? _kOrange : _kGeofenceColor;
      result.add(Circle(
        circleId:    CircleId(gf.id),
        center:      LatLng(gf.latitude, gf.longitude),
        radius:      gf.radiusMeters,
        fillColor:   color.withOpacity(0.12),
        strokeColor: color.withOpacity(isTriggered ? 0.9 : 0.65),
        strokeWidth: isTriggered ? 3 : 2,
      ));
      result.add(Circle(
        circleId:    CircleId('${gf.id}_glow'),
        center:      LatLng(gf.latitude, gf.longitude),
        radius:      gf.radiusMeters + 6,
        fillColor:   Colors.transparent,
        strokeColor: color.withOpacity(0.20),
        strokeWidth: 8,
      ));
    }

    if (_creating && _pickedCenter != null) {
      result.add(Circle(
        circleId:    const CircleId('preview'),
        center:      _pickedCenter!,
        radius:      _radiusMeters,
        fillColor:   _kGreen.withOpacity(0.10),
        strokeColor: _kGreen.withOpacity(0.75),
        strokeWidth: 2,
      ));
      result.add(Circle(
        circleId:    const CircleId('preview_glow'),
        center:      _pickedCenter!,
        radius:      _radiusMeters + 6,
        fillColor:   Colors.transparent,
        strokeColor: _kGreen.withOpacity(0.18),
        strokeWidth: 8,
      ));
    }

    return result;
  }

  // ── Markers ───────────────────────────────────────────────────────────────
  Set<Marker> get _markers {
    final result = <Marker>{};

    for (final gf in _geofences) {
      result.add(Marker(
        markerId:  MarkerId(gf.id),
        position:  LatLng(gf.latitude, gf.longitude),
        icon:      BitmapDescriptor.defaultMarkerWithHue(
            gf.status == GeofenceStatus.triggered
                ? BitmapDescriptor.hueOrange
                : BitmapDescriptor.hueAzure),
        infoWindow: InfoWindow(
          title:   gf.name,
          snippet: '${gf.radiusMeters.toStringAsFixed(0)} m · ${_alertLabel(gf.alertType)}',
        ),
      ));
    }

    if (_creating && _pickedCenter != null && _centerPinIcon != null) {
      result.add(Marker(
        markerId: const MarkerId('preview_center'),
        position: _pickedCenter!,
        icon:     _centerPinIcon!,
        anchor:   const Offset(0.5, 0.5),
        flat:     true,
      ));
    }

    return result;
  }

  // ── Save geofence ──────────────────────────────────────────────────────────
  Future<void> _saveGeofence() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      _snack('Please enter a geofence name.');
      return;
    }
    if (_pickedCenter == null) {
      _snack('Tap on the map to place the geofence center.');
      return;
    }

    final fleet = context.read<FleetProvider>();
    await fleet.createGeofence(
      vehicleId:    widget.vehicleId,
      name:         name,
      lat:          _pickedCenter!.latitude,
      lng:          _pickedCenter!.longitude,
      radiusMeters: _radiusMeters,
      alertType:    _alertType,
    );

    _nameCtrl.clear();
    setState(() {
      _creating     = false;
      _pickedCenter = null;
      _radiusMeters = 200.0;
      _alertType    = GeofenceAlertType.both;
    });
    _loadGeofences();
    _snack('Geofence "$name" created ✓', color: _kGreen);
  }

  // ── Delete geofence ────────────────────────────────────────────────────────
  Future<void> _deleteGeofence(GeofenceModel gf, AppColorScheme c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: c.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Delete Geofence',
            style: GoogleFonts.rajdhani(
                color: c.textPrimary, fontSize: 18, fontWeight: FontWeight.w700)),
        content: Text(
            'Remove "${gf.name}"? This cannot be undone.',
            style: GoogleFonts.rajdhani(color: c.textSub, fontSize: 14)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel',
                style: GoogleFonts.rajdhani(color: c.textMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Delete',
                style: GoogleFonts.rajdhani(
                    color: _kRed, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (ok != true) return;

    final fleet = context.read<FleetProvider>();
    await fleet.deleteGeofence(gf.id);
    _loadGeofences();
    _snack('Geofence deleted.');
  }

  void _snack(String msg, {Color? color}) {
    final c = AppColors.of(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content:         Text(msg,
          style: GoogleFonts.rajdhani(color: c.textPrimary)),
      backgroundColor: color ?? c.card,
      duration:        const Duration(seconds: 3),
    ));
  }

  String _alertLabel(GeofenceAlertType t) {
    switch (t) {
      case GeofenceAlertType.entry: return 'Entry';
      case GeofenceAlertType.exit:  return 'Exit';
      case GeofenceAlertType.both:  return 'Entry & Exit';
    }
  }

  String _statusLabel(GeofenceStatus s) {
    switch (s) {
      case GeofenceStatus.active:    return 'ACTIVE';
      case GeofenceStatus.triggered: return 'TRIGGERED';
      case GeofenceStatus.inactive:  return 'INACTIVE';
    }
  }

  Color _statusColor(GeofenceStatus s) {
    switch (s) {
      case GeofenceStatus.active:    return _kGreen;
      case GeofenceStatus.triggered: return _kOrange;
      case GeofenceStatus.inactive:  return const Color(0xff6a7890);
    }
  }

  String _radiusLabel(double r) {
    if (r >= 1000) return '${(r / 1000).toStringAsFixed(1)} km';
    return '${r.toStringAsFixed(0)} m';
  }

  // ══════════════════════════════════════════════════════════════════════════
  // BUILD
  // ══════════════════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    // ✅ Read theme colors — rebuilds automatically on dark/light toggle
    final c = AppColors.of(context);

    // ✅ Apply map style reactively whenever theme changes
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyMapStyle(c.isDark));

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: c.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: c.bg,
        body: Stack(children: [

          // ── Map ───────────────────────────────────────────────────────────
          Positioned.fill(
            child: GoogleMap(
              initialCameraPosition: CameraPosition(
                target: _pickedCenter ?? widget.currentPosition,
                zoom:   15.0,
                tilt:   0,
              ),
              onMapCreated: (ctrl) {
                _mapCtrl  = ctrl;
                _mapReady = true;
                _isDarkMap = c.isDark;
                ctrl.setMapStyle(c.isDark ? _kDarkMapStyle : _kLightMapStyle);
              },
              onTap: _creating
                  ? (pos) => setState(() => _pickedCenter = pos)
                  : null,
              circles:                 _circles,
              markers:                 _markers,
              myLocationEnabled:       true,
              myLocationButtonEnabled: false,
              zoomControlsEnabled:     false,
              mapToolbarEnabled:       false,
              compassEnabled:          true,
            ),
          ),

          // ── Top gradient (adapts to theme) ─────────────────────────────
          Positioned(
            top: 0, left: 0, right: 0, height: 160,
            child: IgnorePointer(
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end:   Alignment.bottomCenter,
                    colors: [
                      c.bg.withOpacity(0.95),
                      c.bg.withOpacity(0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // ── Top bar ─────────────────────────────────────────────────────
          _buildTopBar(c),

          // ── Creation tap hint ────────────────────────────────────────────
          if (_creating && _pickedCenter == null)
            Positioned(
              top: 115, left: 60, right: 60,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color:        c.card.withOpacity(0.97),
                  borderRadius: BorderRadius.circular(16),
                  border:       Border.all(color: _kGreen.withOpacity(0.35)),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withOpacity(0.3), blurRadius: 20),
                  ],
                ),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Icon(Icons.touch_app_rounded, color: _kGreen, size: 16),
                  const SizedBox(width: 8),
                  Text('Tap on the map to place geofence center',
                      style: GoogleFonts.rajdhani(
                          color: _kGreen, fontSize: 12, fontWeight: FontWeight.w600)),
                ]),
              ).animate().fadeIn(duration: 300.ms).slideY(begin: -0.2),
            ),

          // ── Bottom sheet ─────────────────────────────────────────────────
          Positioned(
            bottom: 0, left: 0, right: 0,
            child: _creating
                ? _buildCreationPanel(c)
                : _buildListPanel(c),
          ),
        ]),
      ),
    );
  }

  // ── Top bar ────────────────────────────────────────────────────────────────
  Widget _buildTopBar(AppColorScheme c) {
    return Positioned(
      top: 0, left: 0, right: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Row(children: [

            // Back button
            GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color:        c.card.withOpacity(0.90),
                  borderRadius: BorderRadius.circular(14),
                  border:       Border.all(color: c.border),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withOpacity(0.20), blurRadius: 8),
                  ],
                ),
                child: Icon(Icons.arrow_back_ios_new_rounded,
                    color: c.textPrimary, size: 18),
              ),
            ),
            const SizedBox(width: 10),

            // Title bar
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color:        c.card.withOpacity(0.90),
                  borderRadius: BorderRadius.circular(16),
                  border:       Border.all(color: c.border),
                ),
                child: Row(children: [
                  ShaderMask(
                    shaderCallback: (r) => LinearGradient(
                        colors: [_kGeofenceColor, _kPurple]).createShader(r),
                    child: const Icon(Icons.crop_free_rounded,
                        color: Colors.white, size: 16)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Geofences',
                            style: GoogleFonts.rajdhani(
                                color: c.textPrimary, fontSize: 14,
                                fontWeight: FontWeight.w700, letterSpacing: 0.5)),
                        Text(widget.vehicleName,
                            style: GoogleFonts.rajdhani(
                                color: _kGeofenceColor, fontSize: 10),
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(width: 8),

            // Add / cancel button
            GestureDetector(
              onTap: () {
                setState(() {
                  _creating     = !_creating;
                  _pickedCenter = null;
                  _nameCtrl.clear();
                });
                if (_creating) {
                  _mapCtrl?.animateCamera(
                    CameraUpdate.newCameraPosition(
                      CameraPosition(
                          target: widget.currentPosition, zoom: 15.0),
                    ),
                  );
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  gradient: _creating
                      ? const LinearGradient(
                          colors: [_kRed, Color(0xffff2244)])
                      : LinearGradient(
                          colors: [_kGeofenceColor, _kPurple]),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: (_creating ? _kRed : _kGeofenceColor)
                          .withOpacity(0.40),
                      blurRadius: 12,
                    ),
                  ],
                ),
                child: Icon(
                  _creating ? Icons.close_rounded : Icons.add_rounded,
                  color: Colors.white, size: 20),
              ),
            ),
          ]),
        ),
      ),
    ).animate().fadeIn(duration: 400.ms).slideY(begin: -0.2, end: 0);
  }

  // ── Geofence list panel ────────────────────────────────────────────────────
  Widget _buildListPanel(AppColorScheme c) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 380),
      curve:    Curves.easeOutCubic,
      decoration: BoxDecoration(
        color:        c.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border:       Border.all(color: _kGeofenceColor.withOpacity(0.10)),
        boxShadow: [
          BoxShadow(
              color: _kGeofenceColor.withOpacity(0.06),
              blurRadius: 30,
              offset: const Offset(0, -6)),
          BoxShadow(
              color: Colors.black.withOpacity(c.isDark ? 0.6 : 0.12),
              blurRadius: 20),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [

          // Top accent line
          Container(
            height: 2,
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [
                Colors.transparent,
                _kGeofenceColor.withOpacity(0.9),
                _kPurple.withOpacity(0.5),
                Colors.transparent,
              ]),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            ),
          ),

          // Handle
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 10, 0, 0),
            child: Center(
              child: Container(
                width: 36, height: 3,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [
                    _kGeofenceColor.withOpacity(0.4),
                    _kGeofenceColor.withOpacity(0.15),
                  ]),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),

          // Header row
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Row(children: [
              const Icon(Icons.crop_free_rounded, color: _kGeofenceColor, size: 14),
              const SizedBox(width: 6),
              Text(
                '${_geofences.length} GEOFENCE${_geofences.length == 1 ? "" : "S"}',
                style: GoogleFonts.rajdhani(
                    color: c.textMuted, fontSize: 10,
                    fontWeight: FontWeight.w700, letterSpacing: 1.5),
              ),
              const Spacer(),
              if (_geofences.isNotEmpty)
                Text('Tap map marker for info',
                    style: GoogleFonts.rajdhani(color: c.textMuted, fontSize: 9)),
            ]),
          ),

          Container(height: 1, color: c.border),

          if (_geofences.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Column(children: [
                Icon(Icons.crop_free_rounded,
                    color: _kGeofenceColor.withOpacity(0.25), size: 42),
                const SizedBox(height: 10),
                Text('No geofences yet',
                    style: GoogleFonts.rajdhani(
                        color: c.textMuted, fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text('Tap + to create one',
                    style: GoogleFonts.rajdhani(color: c.textMuted, fontSize: 11)),
              ]),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: 6),
                itemCount: _geofences.length,
                itemBuilder: (_, i) => _buildGeofenceCard(_geofences[i], c),
              ),
            ),

          const SizedBox(height: 16),
        ],
      ),
    ).animate().slideY(begin: 1, end: 0, duration: 500.ms, curve: Curves.easeOutCubic);
  }

  Widget _buildGeofenceCard(GeofenceModel gf, AppColorScheme c) {
    final sColor      = _statusColor(gf.status);
    final isTriggered = gf.status == GeofenceStatus.triggered;

    return GestureDetector(
      onTap: () {
        _mapCtrl?.animateCamera(CameraUpdate.newCameraPosition(
            CameraPosition(
                target: LatLng(gf.latitude, gf.longitude), zoom: 15.0)));
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin:   const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        padding:  const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isTriggered
              ? _kOrange.withOpacity(0.06)
              : c.cardMid,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: sColor.withOpacity(isTriggered ? 0.45 : 0.18),
          ),
        ),
        child: Row(children: [

          // Icon box
          Container(
            width: 40, height: 40,
            decoration: BoxDecoration(
              color:        sColor.withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
              border:       Border.all(color: sColor.withOpacity(0.30)),
            ),
            child: Stack(children: [
              Center(child: Icon(
                  Icons.crop_free_rounded, color: sColor, size: 18)),
              if (isTriggered)
                Positioned(
                  right: 2, top: 2,
                  child: AnimatedBuilder(
                    animation: _pulseCtrl,
                    builder: (_, __) => Container(
                      width: 8, height: 8,
                      decoration: BoxDecoration(
                        color: _kOrange.withOpacity(
                            0.6 + 0.4 * _pulseCtrl.value),
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(
                            color: _kOrange.withOpacity(0.5), blurRadius: 6)],
                      ),
                    ),
                  ),
                ),
            ]),
          ),
          const SizedBox(width: 10),

          // Info
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(gf.name,
                    style: GoogleFonts.rajdhani(
                        color: c.textPrimary, fontSize: 13,
                        fontWeight: FontWeight.w700),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Row(children: [
                  Text(_radiusLabel(gf.radiusMeters),
                      style: GoogleFonts.rajdhani(
                          color: c.textMuted, fontSize: 10)),
                  const SizedBox(width: 8),
                  Text('·',
                      style: GoogleFonts.rajdhani(
                          color: c.textMuted, fontSize: 10)),
                  const SizedBox(width: 8),
                  Text(_alertLabel(gf.alertType),
                      style: GoogleFonts.rajdhani(
                          color: _kGeofenceColor, fontSize: 10)),
                ]),
                const SizedBox(height: 2),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color:        sColor.withOpacity(0.10),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(_statusLabel(gf.status),
                      style: TextStyle(
                          color: sColor, fontSize: 8,
                          fontWeight: FontWeight.w800, letterSpacing: 0.5)),
                ),
              ],
            ),
          ),

          // Delete button
          GestureDetector(
            onTap: () => _deleteGeofence(gf, c),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color:        _kRed.withOpacity(0.10),
                borderRadius: BorderRadius.circular(10),
                border:       Border.all(color: _kRed.withOpacity(0.25)),
              ),
              child: const Icon(Icons.delete_outline_rounded,
                  color: _kRed, size: 16),
            ),
          ),
        ]),
      ),
    );
  }

  // ── Creation panel ─────────────────────────────────────────────────────────
  Widget _buildCreationPanel(AppColorScheme c) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 380),
      curve:    Curves.easeOutCubic,
      decoration: BoxDecoration(
        color:        c.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border:       Border.all(color: _kGreen.withOpacity(0.15)),
        boxShadow: [
          BoxShadow(
              color: _kGreen.withOpacity(0.06),
              blurRadius: 30,
              offset: const Offset(0, -6)),
          BoxShadow(
              color: Colors.black.withOpacity(c.isDark ? 0.6 : 0.12),
              blurRadius: 20),
        ],
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom + 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [

          // Top accent line
          Container(
            height: 2,
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [
                Colors.transparent,
                _kGreen.withOpacity(0.9),
                _kPurple.withOpacity(0.5),
                Colors.transparent,
              ]),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            ),
          ),

          // Handle
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 10, 0, 0),
            child: Center(
              child: Container(
                width: 36, height: 3,
                decoration: BoxDecoration(
                  color: _kGreen.withOpacity(0.35),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Row(children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                      colors: [_kGreen, Color(0xff00c887)]),
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [BoxShadow(
                      color: _kGreen.withOpacity(0.40), blurRadius: 10)],
                ),
                child: const Icon(Icons.add_location_alt_rounded,
                    color: Colors.white, size: 16),
              ),
              const SizedBox(width: 10),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('New Geofence',
                    style: GoogleFonts.rajdhani(
                        color: c.textPrimary, fontSize: 15,
                        fontWeight: FontWeight.w700)),
                Text('for ${widget.vehicleName}',
                    style: GoogleFonts.rajdhani(
                        color: _kGreen, fontSize: 10)),
              ]),
              const Spacer(),
              if (_pickedCenter != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color:        _kGreen.withOpacity(0.10),
                    borderRadius: BorderRadius.circular(8),
                    border:       Border.all(color: _kGreen.withOpacity(0.30)),
                  ),
                  child: Row(children: [
                    const Icon(Icons.check_circle_rounded,
                        color: _kGreen, size: 12),
                    const SizedBox(width: 4),
                    Text('Location set',
                        style: GoogleFonts.rajdhani(
                            color: _kGreen, fontSize: 10,
                            fontWeight: FontWeight.w700)),
                  ]),
                ),
            ]),
          ),

          Container(height: 1, color: c.border),
          const SizedBox(height: 14),

          // ── Name input ──────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('GEOFENCE NAME',
                    style: GoogleFonts.rajdhani(
                        color: c.textMuted, fontSize: 9,
                        fontWeight: FontWeight.w700, letterSpacing: 1.5)),
                const SizedBox(height: 6),
                Container(
                  decoration: BoxDecoration(
                    color:        c.cardMid,
                    borderRadius: BorderRadius.circular(14),
                    border:       Border.all(
                        color: _kGeofenceColor.withOpacity(0.25)),
                  ),
                  child: TextField(
                    controller: _nameCtrl,
                    style: GoogleFonts.rajdhani(
                        color: c.textPrimary, fontSize: 14,
                        fontWeight: FontWeight.w600),
                    decoration: InputDecoration(
                      hintText:  'e.g. Office Zone, Depot, School',
                      hintStyle: GoogleFonts.rajdhani(
                          color: c.textMuted, fontSize: 13),
                      prefixIcon: const Icon(Icons.label_rounded,
                          color: _kGeofenceColor, size: 16),
                      border:         InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 14),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // ── Radius slider ───────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Text('RADIUS',
                      style: GoogleFonts.rajdhani(
                          color: c.textMuted, fontSize: 9,
                          fontWeight: FontWeight.w700, letterSpacing: 1.5)),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color:        _kGeofenceColor.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(8),
                      border:       Border.all(
                          color: _kGeofenceColor.withOpacity(0.30)),
                    ),
                    child: Text(_radiusLabel(_radiusMeters),
                        style: GoogleFonts.orbitron(
                            color: _kGeofenceColor, fontSize: 12,
                            fontWeight: FontWeight.w700)),
                  ),
                ]),
                const SizedBox(height: 4),
                SliderTheme(
                  data: SliderThemeData(
                    trackHeight:        3,
                    activeTrackColor:   _kGeofenceColor,
                    inactiveTrackColor: c.border,
                    thumbColor:         _kGeofenceColor,
                    overlayColor:       _kGeofenceColor.withOpacity(0.15),
                  ),
                  child: Slider(
                    value:     _radiusMeters,
                    min:       50,
                    max:       5000,
                    divisions: 99,
                    onChanged: (v) => setState(() => _radiusMeters = v),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('50 m',
                        style: GoogleFonts.rajdhani(
                            color: c.textMuted, fontSize: 9)),
                    Text('5 km',
                        style: GoogleFonts.rajdhani(
                            color: c.textMuted, fontSize: 9)),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // ── Alert type selector ─────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('ALERT TYPE',
                    style: GoogleFonts.rajdhani(
                        color: c.textMuted, fontSize: 9,
                        fontWeight: FontWeight.w700, letterSpacing: 1.5)),
                const SizedBox(height: 8),
                Row(
                  children: GeofenceAlertType.values.map((t) {
                    final sel   = t == _alertType;
                    final color = t == GeofenceAlertType.entry
                        ? _kGreen
                        : t == GeofenceAlertType.exit
                            ? _kRed
                            : _kGeofenceColor;
                    return Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _alertType = t),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          margin:  const EdgeInsets.symmetric(horizontal: 3),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            color: sel
                                ? color.withOpacity(0.15)
                                : c.cardMid,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: sel
                                  ? color.withOpacity(0.55)
                                  : c.border,
                            ),
                          ),
                          child: Column(children: [
                            Icon(
                              t == GeofenceAlertType.entry
                                  ? Icons.login_rounded
                                  : t == GeofenceAlertType.exit
                                      ? Icons.logout_rounded
                                      : Icons.sync_alt_rounded,
                              color: sel ? color : c.textMuted,
                              size:  18,
                            ),
                            const SizedBox(height: 4),
                            Text(_alertLabel(t),
                                style: GoogleFonts.rajdhani(
                                    color: sel ? color : c.textMuted,
                                    fontSize: 10,
                                    fontWeight: sel
                                        ? FontWeight.w700
                                        : FontWeight.w500),
                                textAlign: TextAlign.center),
                          ]),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),

          // ── Save button ─────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GestureDetector(
              onTap: _saveGeofence,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width:   double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: _pickedCenter != null
                        ? [_kGreen, const Color(0xff00c887)]
                        : [c.cardMid, c.cardMid],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: _pickedCenter != null
                      ? [BoxShadow(
                          color:  _kGreen.withOpacity(0.40),
                          blurRadius: 16,
                          offset: const Offset(0, 4))]
                      : [],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.save_rounded,
                        color: _pickedCenter != null
                            ? Colors.white
                            : c.textMuted,
                        size: 18),
                    const SizedBox(width: 8),
                    Text('Create Geofence',
                        style: GoogleFonts.rajdhani(
                            color: _pickedCenter != null
                                ? Colors.white
                                : c.textMuted,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5)),
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(height: 10),
        ]),
      ),
    ).animate().slideY(begin: 1, end: 0, duration: 500.ms, curve: Curves.easeOutCubic);
  }
}