// lib/screens/live_tracking_screen.dart
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../models/vehicle_model.dart';
import '../providers/fleet_provider.dart';
import '../services/location_service.dart';
import 'alerts_screen.dart';

// ── Palette ────────────────────────────────────────────────────────────────────
const _bgDark       = Color(0xff060610);
const _cardDark     = Color(0xff0d0d1f);
const _cardMid      = Color(0xff13132a);
const _accentBlue   = Color(0xff4f8ef7);
const _accentPurple = Color(0xff7c5ff5);
const _statusGreen  = Color(0xff00e5a0);
const _statusOrange = Color(0xffffb547);
const _statusRed    = Color(0xffff4f6a);

// ── Poll interval — must match backend (iopgps.poller.js) ─────────────────────
const _kPollIntervalMs = 10000; // 10 seconds

// ═════════════════════════════════════════════════════════════════════════════
//  SMOOTH POSITION INTERPOLATOR
// ═════════════════════════════════════════════════════════════════════════════
class _Interpolator {
  LatLng  fromPos;
  LatLng  toPos;
  double  fromHeading;
  double  toHeading;
  double  currentHeading;
  LatLng  currentPos;
  int startMs;
  final int durationMs;

  _Interpolator({
    required this.fromPos,
    required this.toPos,
    required this.fromHeading,
    required this.toHeading,
    required this.startMs,
    this.durationMs = _kPollIntervalMs,
  })  : currentPos     = fromPos,
        currentHeading = fromHeading;

  bool tick() {
    final elapsed  = DateTime.now().millisecondsSinceEpoch - startMs;
    final t        = (elapsed / durationMs).clamp(0.0, 1.0);
    final eased    = _easeInOut(t);

    currentPos = LatLng(
      fromPos.latitude  + (toPos.latitude  - fromPos.latitude)  * eased,
      fromPos.longitude + (toPos.longitude - fromPos.longitude) * eased,
    );

    double dH = toHeading - fromHeading;
    if (dH >  180) dH -= 360;
    if (dH < -180) dH += 360;
    currentHeading = (fromHeading + dH * eased) % 360;

    return t < 1.0;
  }

  void retarget(LatLng newTo, double newHeading) {
    fromPos     = currentPos;
    fromHeading = currentHeading;
    toPos       = newTo;
    toHeading   = newHeading;
    startMs     = DateTime.now().millisecondsSinceEpoch;
  }

  static double _easeInOut(double t) =>
      t < 0.5 ? 2 * t * t : -1 + (4 - 2 * t) * t;
}

// ── Vehicle runtime state ─────────────────────────────────────────────────────
class _VState {
  final LatLng position;
  final double heading;
  final double speed;
  final VehicleStatus status;
  final DateTime lastSeen;
  final Duration driveTime;
  final double distanceKm;
  final double todayDistanceKm;
  final double totalDistanceKm;
  final int    gpsSatellites;
  final double gpsAccuracy;     // metres
  final double maxSpeedKmh;
  final int    stopCount;

  const _VState({
    required this.position,
    required this.heading,
    required this.speed,
    required this.status,
    required this.lastSeen,
    this.driveTime       = Duration.zero,
    this.distanceKm      = 0.0,
    this.todayDistanceKm = 0.0,
    this.totalDistanceKm = 0.0,
    this.gpsSatellites   = 0,
    this.gpsAccuracy     = 0.0,
    this.maxSpeedKmh     = 0.0,
    this.stopCount       = 0,
  });

  _VState copyWith({
    LatLng? position, double? heading, double? speed,
    VehicleStatus? status, DateTime? lastSeen,
    Duration? driveTime, double? distanceKm,
    double? todayDistanceKm, double? totalDistanceKm,
    int? gpsSatellites, double? gpsAccuracy,
    double? maxSpeedKmh, int? stopCount,
  }) => _VState(
    position:        position        ?? this.position,
    heading:         heading         ?? this.heading,
    speed:           speed           ?? this.speed,
    status:          status          ?? this.status,
    lastSeen:        lastSeen        ?? this.lastSeen,
    driveTime:       driveTime       ?? this.driveTime,
    distanceKm:      distanceKm      ?? this.distanceKm,
    todayDistanceKm: todayDistanceKm ?? this.todayDistanceKm,
    totalDistanceKm: totalDistanceKm ?? this.totalDistanceKm,
    gpsSatellites:   gpsSatellites   ?? this.gpsSatellites,
    gpsAccuracy:     gpsAccuracy     ?? this.gpsAccuracy,
    maxSpeedKmh:     maxSpeedKmh     ?? this.maxSpeedKmh,
    stopCount:       stopCount       ?? this.stopCount,
  );

  bool get isMoving => status == VehicleStatus.moving;
  bool get isIdle   => status == VehicleStatus.idle;
  bool get isParked => status == VehicleStatus.parked;
}

// ─────────────────────────────────────────────────────────────────────────────
class LiveTrackingScreen extends StatefulWidget {
  final String? selectedVehicleId;

  const LiveTrackingScreen({
    super.key,
    this.selectedVehicleId,
    required List<dynamic> vehicles,
  });

  @override
  State<LiveTrackingScreen> createState() => _LiveTrackingScreenState();
}

class _LiveTrackingScreenState extends State<LiveTrackingScreen>
    with TickerProviderStateMixin {

  GoogleMapController? _mapController;
  Timer?               _cameraTimer;
  bool                 _iconsLoaded = false;

  final Map<String, _VState>           _states      = {};
  final Map<String, Marker>            _markerCache = {};
  final Map<String, BitmapDescriptor>  _icons       = {};
  Set<Marker>? _markerSnapshot;
  bool         _markersDirty = true;

  final Map<String, _Interpolator> _interpolators = {};
  Ticker? _ticker;
  bool    _tickerRunning = false;

  String? _activeId;
  bool    _panelExpanded  = false;
  bool    _trafficEnabled = true;
  int     _mapType        = 0;
  bool    _sidebarVisible = false;

  late AnimationController _pulseCtrl;
  late AnimationController _shimmerCtrl;
  Timer?                   _driveTimer;
  final ValueNotifier<void> _driveTick = ValueNotifier(null);

  FleetProvider? _fleet;

  static const _worldCenter = LatLng(20.0, 0.0);
  static const _worldZoom   = 2.5;

  // ── Vehicle type → asset path mapping ────────────────────────────────────────
  // Place your images at: assets/vehicles/car.png, truck.png, etc.
  static const _vehicleAssets = {
    'car':       'assets/vehicles/car.png',
    'truck':     'assets/vehicles/truck.png',
    'bike':      'assets/vehicles/bike.png',
    'auto':      'assets/vehicles/auto.png',
    'bus':       'assets/vehicles/bus.png',
    'van':       'assets/vehicles/van.png',
    'ambulance': 'assets/vehicles/ambulance.png',
    'tractor':   'assets/vehicles/tractor.png',
  };

  // Fallback accent colors per type (used only if asset fails to load)
  static const _vehicleColors = {
    'car':       _accentBlue,
    'truck':     _statusOrange,
    'bike':      _statusGreen,
    'auto':      Color(0xffa78bfa),
    'bus':       _statusRed,
    'van':       Color(0xff06d6c8),
    'ambulance': _statusRed,
    'tractor':   Color(0xffb5e550),
  };

  // ── INIT ──────────────────────────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();

    _pulseCtrl = AnimationController(
      vsync: this, duration: const Duration(seconds: 2))..repeat(reverse: true);
    _shimmerCtrl = AnimationController(
      vsync: this, duration: const Duration(seconds: 3))..repeat();

    _ticker = createTicker(_onTick);

    _loadIcons();

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      _fleet = context.read<FleetProvider>();
      _activeId = widget.selectedVehicleId ??
          (_fleet!.vehicles.isNotEmpty ? _fleet!.vehicles.first.id : null);

      _seedStates(_fleet!.vehicles);
      _fleet!.setVehicleMovementHandler(_onMovement);
      _startDriveTimer();
      _startTicker();

      await _smartInitCamera();
    });
  }

  // ── TICKER ────────────────────────────────────────────────────────────────────
  void _startTicker() {
    if (!_tickerRunning) {
      _ticker?.start();
      _tickerRunning = true;
    }
  }

  void _onTick(Duration elapsed) {
    if (_interpolators.isEmpty) return;

    bool anyActive   = false;
    bool needsRebuild = false;

    for (final entry in _interpolators.entries) {
      final id     = entry.key;
      final interp = entry.value;
      final stillGoing = interp.tick();
      if (stillGoing) anyActive = true;

      final cached = _markerCache[id];
      if (cached != null) {
        final newMarker = cached.copyWith(
          positionParam: interp.currentPos,
          rotationParam: interp.currentHeading,
        );
        _markerCache[id]  = newMarker;
        _markerSnapshot   = null;
        needsRebuild      = true;
      }
    }

    if (needsRebuild && mounted) {
      setState(() {
        _markerSnapshot = _markerCache.values.toSet();
      });
    }

    if (!anyActive) {
      _interpolators.removeWhere((_, v) => !v.tick());
    }
  }

  // ── SMART CAMERA ──────────────────────────────────────────────────────────────
  Future<void> _smartInitCamera() async {
    if (!mounted) return;

    if (_activeId != null) {
      final s = _states[_activeId!];
      if (s != null &&
          !_isInvalidCoord(s.position.latitude, s.position.longitude)) {
        _mapController?.animateCamera(CameraUpdate.newCameraPosition(
          CameraPosition(target: s.position, zoom: 15.5, tilt: 30),
        ));
        return;
      }

      final vehicle = _fleet?.vehicles.cast<VehicleModel?>().firstWhere(
        (v) => v?.id == _activeId, orElse: () => null);
      if (vehicle != null &&
          vehicle.lat != null && vehicle.lng != null &&
          !_isInvalidCoord(vehicle.lat!, vehicle.lng!)) {
        _mapController?.animateCamera(CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(vehicle.lat!, vehicle.lng!),
            zoom: 15.5, tilt: 20),
        ));
        return;
      }
    }

    if (_fleet != null) {
      for (final v in _fleet!.vehicles) {
        final s = _states[v.id];
        if (s != null &&
            !_isInvalidCoord(s.position.latitude, s.position.longitude)) {
          _mapController?.animateCamera(CameraUpdate.newCameraPosition(
            CameraPosition(target: s.position, zoom: 13)));
          return;
        }
        if (v.lat != null && v.lng != null &&
            !_isInvalidCoord(v.lat!, v.lng!)) {
          _mapController?.animateCamera(CameraUpdate.newCameraPosition(
            CameraPosition(target: LatLng(v.lat!, v.lng!), zoom: 13)));
          return;
        }
      }
    }

    _mapController?.animateCamera(CameraUpdate.newCameraPosition(
      const CameraPosition(target: _worldCenter, zoom: _worldZoom)));
  }

  bool _isInvalidCoord(double lat, double lng) {
    if (lat == 0.0 && lng == 0.0) return true;
    if (lat.isNaN || lng.isNaN || lat.isInfinite || lng.isInfinite) return true;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return true;
    return false;
  }

  // ── SEED STATES ───────────────────────────────────────────────────────────────
  void _seedStates(List<VehicleModel> vehicles) {
    bool dirty = false;
    for (final v in vehicles) {
      if (!_states.containsKey(v.id)) {
        dirty = true;
        final lat = v.lat ?? 0.0;
        final lng = v.lng ?? 0.0;
        _states[v.id] = _VState(
          position:  LatLng(lat, lng),
          heading:   v.heading,
          speed:     v.speed,
          status:    v.status,
          lastSeen:  v.lastUpdate,
        );
      }
    }
    if (dirty) {
      _markersDirty   = true;
      _markerSnapshot = null;
    }
  }

  // ── ON MOVEMENT ───────────────────────────────────────────────────────────────
  void _onMovement(Map<String, dynamic> data) {
    if (!mounted) return;
    final id = data['id']?.toString() ?? data['vehicleId']?.toString() ?? '';
    if (id.isEmpty) return;

    double? parse(dynamic v) {
      if (v == null) return null;
      if (v is num) return v.toDouble();
      return double.tryParse(v.toString());
    }

    final lat     = parse(data['lat']     ?? data['latitude']);
    final lng     = parse(data['lng']     ?? data['longitude']);
    final heading = parse(data['heading']) ?? 0.0;
    final speed   = parse(data['speed'])   ?? 0.0;

    // GPS quality fields from server payload
    final satellites = (data['satellites'] as num?)?.toInt() ??
                       (data['gpsSatellites'] as num?)?.toInt() ?? 0;
    final accuracy   = parse(data['accuracy'] ?? data['gpsAccuracy']) ?? 0.0;

    if (lat == null || lng == null) return;
    if (_isInvalidCoord(lat, lng)) return;

    final newPos = LatLng(lat, lng);
    final prev   = _states[id];

    // Session distance (accumulated since app open)
    double newDist = prev?.distanceKm ?? 0.0;
    if (prev != null &&
        !_isInvalidCoord(prev.position.latitude, prev.position.longitude)) {
      newDist += _haversine(prev.position, newPos);
    }

    // Today distance — prefer server value, fallback to accumulated
    final serverTodayKm = parse(data['todayDistance'] ?? data['todayKm']);
    final newTodayKm    = serverTodayKm ?? (prev?.todayDistanceKm ?? 0.0) + (newDist - (prev?.distanceKm ?? 0.0)).clamp(0.0, double.infinity);

    // Odometer / total distance — prefer server
    final serverTotalKm = parse(data['totalDistance'] ?? data['odometerKm']);
    final newTotalKm    = serverTotalKm ?? prev?.totalDistanceKm ?? 0.0;

    // Max speed
    final prevMax   = prev?.maxSpeedKmh ?? 0.0;
    final newMaxSpd = speed > prevMax ? speed : prevMax;

    // Stop count — bumped when transitioning from moving→idle/parked
    int newStops = prev?.stopCount ?? 0;
    final wasMoving = prev?.isMoving ?? false;
    if (wasMoving && speed <= 2) newStops++;

    VehicleStatus st = prev?.status ?? VehicleStatus.idle;
    final stStr = data['status']?.toString().toLowerCase() ?? '';
    if (stStr.isNotEmpty) {
      st = VehicleStatus.values.firstWhere(
        (e) => e.name.toLowerCase() == stStr,
        orElse: () => speed > 2 ? VehicleStatus.moving : VehicleStatus.idle,
      );
    } else {
      st = speed > 2 ? VehicleStatus.moving : VehicleStatus.idle;
    }

    _states[id] = (prev ?? _VState(
      position: newPos, heading: heading, speed: speed,
      status: st, lastSeen: DateTime.now(),
    )).copyWith(
      position:        newPos,
      heading:         heading,
      speed:           speed,
      status:          st,
      lastSeen:        DateTime.now(),
      distanceKm:      newDist,
      todayDistanceKm: newTodayKm,
      totalDistanceKm: newTotalKm,
      gpsSatellites:   satellites,
      gpsAccuracy:     accuracy,
      maxSpeedKmh:     newMaxSpd,
      stopCount:        newStops,
    );

    _startOrUpdateInterpolator(id, prev?.position ?? newPos,
        prev?.heading ?? heading, newPos, heading);

    if (id == _activeId) _debouncedCamera(newPos);
    if (mounted) setState(() {});
  }

  // ── INTERPOLATOR MANAGEMENT ───────────────────────────────────────────────────
  void _startOrUpdateInterpolator(
      String id, LatLng from, double fromH, LatLng to, double toH) {

    if (_isSameCoord(from, to) && (fromH - toH).abs() < 0.5) return;

    final existing = _interpolators[id];
    if (existing != null) {
      existing.retarget(to, toH);
    } else {
      _interpolators[id] = _Interpolator(
        fromPos:     from,
        toPos:       to,
        fromHeading: fromH,
        toHeading:   toH,
        startMs:     DateTime.now().millisecondsSinceEpoch,
        durationMs:  _kPollIntervalMs,
      );
    }

    _ensureMarkerExists(id);
    _startTicker();
  }

  bool _isSameCoord(LatLng a, LatLng b) =>
      (a.latitude - b.latitude).abs() < 0.000001 &&
      (a.longitude - b.longitude).abs() < 0.000001;

  void _ensureMarkerExists(String id) {
    if (_markerCache.containsKey(id)) return;
    _markersDirty = true;
  }

  void _invalidateMarker(String id) {
    _markerCache.remove(id);
    _markersDirty   = true;
    _markerSnapshot = null;
  }

  // ── BUILD MARKERS ─────────────────────────────────────────────────────────────
  Set<Marker> _getMarkers(List<VehicleModel> vehicles) {
    if (!_markersDirty && _markerSnapshot != null) return _markerSnapshot!;

    for (final v in vehicles) {
      if (_markerCache.containsKey(v.id)) continue;

      final s      = _states[v.id];
      final interp = _interpolators[v.id];

      final pos = interp?.currentPos ??
          ((s != null &&
                  !_isInvalidCoord(
                      s.position.latitude, s.position.longitude))
              ? s.position
              : (v.lat != null &&
                      v.lng != null &&
                      !_isInvalidCoord(v.lat!, v.lng!))
                  ? LatLng(v.lat!, v.lng!)
                  : null);

      if (pos == null) continue;

      final rot  = interp?.currentHeading ?? s?.heading ?? v.heading;
      final icon = _iconsLoaded
          ? (_icons[v.vehicleTypeKey] ?? _fallbackIcon(v.vehicleTypeKey))
          : BitmapDescriptor.defaultMarker;

      _markerCache[v.id] = Marker(
        markerId:   MarkerId(v.id),
        position:   pos,
        rotation:   rot,
        icon:       icon,
        anchor:     const Offset(0.5, 0.5),
        flat:       true,
        zIndex:     v.id == _activeId ? 2 : 1,
        onTap:      () => _selectVehicle(v),
        infoWindow: InfoWindow(
          title:   v.displayName,
          snippet: '${s?.speed.toStringAsFixed(0) ?? '0'} km/h'
                   '${v.pocName != null ? " · ${v.pocName}" : ""}',
        ),
      );
    }

    _markersDirty   = false;
    _markerSnapshot = _markerCache.values.toSet();
    return _markerSnapshot!;
  }

  BitmapDescriptor _fallbackIcon(String typeKey) =>
      BitmapDescriptor.defaultMarkerWithHue(switch (typeKey) {
        'truck'     => BitmapDescriptor.hueOrange,
        'bike'      => BitmapDescriptor.hueGreen,
        'auto'      => BitmapDescriptor.hueViolet,
        'bus'       => BitmapDescriptor.hueRed,
        'van'       => BitmapDescriptor.hueCyan,
        'ambulance' => BitmapDescriptor.hueRed,
        'tractor'   => BitmapDescriptor.hueYellow,
        _           => BitmapDescriptor.hueBlue,
      });

  // ── ICON LOADING — asset images with drawn fallback ───────────────────────────
  Future<void> _loadIcons() async {
    for (final entry in _vehicleAssets.entries) {
      final typeKey   = entry.key;
      final assetPath = entry.value;
      try {
        // Try loading from your assets folder first
        _icons[typeKey] = await BitmapDescriptor.fromAssetImage(
          const ImageConfiguration(size: Size(56, 56)),
          assetPath,
        );
      } catch (_) {
        // Asset not found — fall back to the drawn circle icon
        _icons[typeKey] = await _drawIcon(
          _vehicleColors[typeKey] ?? _accentBlue,
        );
      }
    }
    if (!mounted) return;
    _iconsLoaded    = true;
    _markerCache.clear();
    _markersDirty   = true;
    _markerSnapshot = null;
    setState(() {});
  }

  Future<BitmapDescriptor> _drawIcon(Color color) async {
    const sz = 160;
    final rec    = ui.PictureRecorder();
    final canvas = Canvas(rec);
    const cx = sz / 2.0;

    canvas.drawCircle(
      const Offset(cx, cx), sz * 0.46,
      Paint()
        ..color      = color.withOpacity(0.20)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22),
    );
    canvas.drawCircle(
      const Offset(cx, cx), sz * 0.40,
      Paint()
        ..color       = color.withOpacity(0.55)
        ..style       = PaintingStyle.stroke
        ..strokeWidth = 3.5,
    );
    canvas.drawCircle(
      const Offset(cx, cx), sz * 0.34,
      Paint()
        ..color       = color.withOpacity(0.30)
        ..style       = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    canvas.drawCircle(
      const Offset(cx, cx), sz * 0.32,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(sz * 0.38, sz * 0.32), sz * 0.32,
          [
            Color.lerp(color, Colors.white, 0.35)!,
            color,
            color.withOpacity(0.70),
          ],
          [0.0, 0.55, 1.0],
        ),
    );
    final arrowPath = Path()
      ..moveTo(cx, sz * 0.14)
      ..lineTo(cx + sz * 0.10, sz * 0.36)
      ..lineTo(cx - sz * 0.10, sz * 0.36)
      ..close();
    canvas.drawPath(arrowPath,
      Paint()..color = Colors.white.withOpacity(0.88));
    canvas.drawCircle(
      Offset(cx - sz * 0.10, sz * 0.30), sz * 0.09,
      Paint()..color = Colors.white.withOpacity(0.35));

    final img   = await rec.endRecording().toImage(sz, sz);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return BitmapDescriptor.fromBytes(bytes!.buffer.asUint8List());
  }

  // ── CAMERA ────────────────────────────────────────────────────────────────────
  void _debouncedCamera(LatLng target) {
    _cameraTimer?.cancel();
    _cameraTimer = Timer(const Duration(milliseconds: 800), () {
      if (!mounted) return;
      _mapController?.animateCamera(CameraUpdate.newLatLng(target));
    });
  }

  void _startDriveTimer() {
    _driveTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      for (final key in _states.keys.toList()) {
        final s = _states[key]!;
        if (s.isMoving) {
          _states[key] = s.copyWith(
            driveTime: s.driveTime + const Duration(seconds: 1));
        }
      }
      _driveTick.value = null;
    });
  }

  // ── BUILD ─────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Consumer<FleetProvider>(
      builder: (_, fleet, __) {
        final vehicles = fleet.vehicles;
        _seedStates(vehicles);

        if (vehicles.isEmpty) return _buildConnecting();

        if (_activeId != null && !vehicles.any((v) => v.id == _activeId)) {
          _activeId = vehicles.first.id;
        }

        final active = vehicles.firstWhere(
          (v) => v.id == _activeId, orElse: () => vehicles.first);
        final activeState = _states[active.id];

        final LatLng initTarget = () {
          final s = activeState;
          if (s != null &&
              !_isInvalidCoord(s.position.latitude, s.position.longitude)) {
            return s.position;
          }
          if (active.lat != null && active.lng != null &&
              !_isInvalidCoord(active.lat!, active.lng!)) {
            return LatLng(active.lat!, active.lng!);
          }
          return _worldCenter;
        }();

        final double initZoom =
            (initTarget == _worldCenter) ? _worldZoom : 15.5;

        return Scaffold(
          backgroundColor: _bgDark,
          body: Stack(children: [
            Positioned.fill(
              child: GoogleMap(
                initialCameraPosition: CameraPosition(
                  target: initTarget,
                  zoom:   initZoom,
                  tilt:   initTarget == _worldCenter ? 0 : 30,
                ),
                onMapCreated: (c) {
                  _mapController = c;
                  _applyPremiumDarkStyle(c);
                  Future.delayed(const Duration(milliseconds: 300), () {
                    if (mounted) _smartInitCamera();
                  });
                },
                markers:                 _getMarkers(vehicles),
                myLocationEnabled:       true,
                myLocationButtonEnabled: false,
                zoomControlsEnabled:     false,
                mapToolbarEnabled:       false,
                compassEnabled:          false,
                trafficEnabled:          _trafficEnabled,
                rotateGesturesEnabled:   true,
                tiltGesturesEnabled:     true,
                mapType: switch (_mapType) {
                  1 => MapType.satellite,
                  2 => MapType.hybrid,
                  3 => MapType.terrain,
                  _ => MapType.normal,
                },
              ),
            ),

            Positioned(
              top: 0, left: 0, right: 0, height: 140,
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end:   Alignment.bottomCenter,
                      colors: [
                        _bgDark.withOpacity(0.92),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),

            _buildTopBar(fleet, vehicles),
            _buildMapControls(),
            _buildLiveStats(vehicles),
            if (_sidebarVisible) _buildVehicleListOverlay(vehicles),
            _buildBottomPanel(active, activeState),
          ]),
        );
      },
    );
  }

  // ── CONNECTING SCREEN ─────────────────────────────────────────────────────────
  Widget _buildConnecting() => Scaffold(
    backgroundColor: _bgDark,
    body: Center(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Container(
          width: 72, height: 72,
          decoration: BoxDecoration(
            gradient: const RadialGradient(
              colors: [_accentBlue, _accentPurple]),
            borderRadius: BorderRadius.circular(24),
            boxShadow: [BoxShadow(
              color: _accentBlue.withOpacity(0.4), blurRadius: 30)],
          ),
          child: const Icon(Icons.satellite_alt_rounded,
            color: Colors.white, size: 36),
        ).animate().scale(duration: 600.ms, curve: Curves.elasticOut),
        const SizedBox(height: 24),
        Text('Connecting to Fleet…',
          style: GoogleFonts.rajdhani(
            color: Colors.white, fontSize: 20,
            fontWeight: FontWeight.w700, letterSpacing: 1.2)),
        const SizedBox(height: 8),
        Text('Establishing real-time satellite link',
          style: GoogleFonts.rajdhani(
            color: Colors.white38, fontSize: 14)),
        const SizedBox(height: 28),
        const SizedBox(
          width: 200,
          child: LinearProgressIndicator(
            color: _accentBlue, backgroundColor: Colors.white12)),
      ]),
    ),
  );

  // ── TOP BAR ───────────────────────────────────────────────────────────────────
  Widget _buildTopBar(FleetProvider fleet, List<VehicleModel> vehicles) {
    final movingCount = _states.values.where((s) => s.isMoving).length;

    return Positioned(
      top: 0, left: 0, right: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Row(children: [
            _glassBtn(Icons.arrow_back_ios_new_rounded,
              () => Navigator.pop(context)),
            const SizedBox(width: 8),

            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.06),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white12),
                ),
                child: Row(children: [
                  ShaderMask(
                    shaderCallback: (r) => const LinearGradient(
                      colors: [_accentBlue, _accentPurple],
                    ).createShader(r),
                    child: const Icon(Icons.satellite_alt_rounded,
                      color: Colors.white, size: 16),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('NVIQ Live Tracking',
                          style: GoogleFonts.rajdhani(
                            color: Colors.white, fontSize: 14,
                            fontWeight: FontWeight.w700, letterSpacing: 0.6),
                          overflow: TextOverflow.ellipsis, maxLines: 1),
                        Row(children: [
                          AnimatedBuilder(
                            animation: _pulseCtrl,
                            builder: (_, __) => Container(
                              width: 5, height: 5,
                              decoration: BoxDecoration(
                                color: _statusGreen.withOpacity(
                                  0.5 + 0.5 * _pulseCtrl.value),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              '$movingCount moving · ${fleet.totalVehicles} total',
                              style: GoogleFonts.rajdhani(
                                color: _statusGreen, fontSize: 10,
                                letterSpacing: 0.3),
                              overflow: TextOverflow.ellipsis, maxLines: 1),
                          ),
                        ]),
                      ],
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(width: 6),

            GestureDetector(
              onTap: () =>
                setState(() => _sidebarVisible = !_sidebarVisible),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _sidebarVisible
                    ? _accentBlue.withOpacity(0.25)
                    : Colors.white.withOpacity(0.07),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _sidebarVisible
                      ? _accentBlue.withOpacity(0.5)
                      : Colors.white12),
                ),
                child: Icon(Icons.directions_car_rounded,
                  color: _sidebarVisible ? _accentBlue : Colors.white,
                  size: 18),
              ),
            ),
            const SizedBox(width: 6),

            _glassBtn(Icons.center_focus_strong_rounded,
              () => _centerAll(vehicles)),
            const SizedBox(width: 6),

            _glassBtn(Icons.my_location_rounded, () async {
              try {
                final pos = await LocationService().getCurrentPosition();
                _mapController?.animateCamera(
                  CameraUpdate.newCameraPosition(CameraPosition(
                    target: LatLng(pos.lat, pos.lng), zoom: 15)));
              } catch (_) {}
            }),
            const SizedBox(width: 6),

            Stack(clipBehavior: Clip.none, children: [
              _glassBtn(Icons.notifications_active_rounded, () =>
                Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const AlertsScreen()))),
              if (fleet.unreadAlertCount > 0)
                Positioned(
                  right: -4, top: -4,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [_statusRed, Color(0xffff7043)]),
                      shape: BoxShape.circle,
                    ),
                    child: Text('${fleet.unreadAlertCount}',
                      style: const TextStyle(
                        color: Colors.white, fontSize: 9,
                        fontWeight: FontWeight.bold)),
                  ),
                ),
            ]),
          ]),
        ),
      ),
    ).animate().fadeIn(duration: 400.ms).slideY(begin: -0.2, end: 0);
  }

  // ── MAP CONTROLS ──────────────────────────────────────────────────────────────
  Widget _buildMapControls() {
    final mapIcons = [
      (Icons.map_rounded,       'Normal'),
      (Icons.satellite_rounded, 'Satellite'),
      (Icons.layers_rounded,    'Hybrid'),
      (Icons.terrain_rounded,   'Terrain'),
    ];

    return Positioned(
      left: 12, top: 120,
      child: Column(children: [
        Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: _cardMid.withOpacity(0.92),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white10),
          ),
          child: Column(
            children: List.generate(mapIcons.length, (i) {
              final selected = i == _mapType;
              return GestureDetector(
                onTap: () => setState(() {
                  _mapType = i;
                  _markerCache.clear();
                  _markersDirty   = true;
                  _markerSnapshot = null;
                }),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin:  const EdgeInsets.symmetric(vertical: 2),
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    gradient: selected
                      ? const LinearGradient(
                          colors: [_accentBlue, _accentPurple])
                      : null,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(mapIcons[i].$1,
                    color: selected ? Colors.white : Colors.white38,
                    size: 16),
                ),
              );
            }),
          ),
        ),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: () => setState(() => _trafficEnabled = !_trafficEnabled),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: _trafficEnabled
                ? _statusGreen.withOpacity(0.15)
                : _cardMid.withOpacity(0.92),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _trafficEnabled
                  ? _statusGreen.withOpacity(0.5)
                  : Colors.white10),
            ),
            child: Icon(Icons.traffic_rounded,
              color: _trafficEnabled ? _statusGreen : Colors.white30,
              size: 16),
          ),
        ),
      ]),
    ).animate().slideX(
      begin: -1, end: 0,
      duration: 500.ms, curve: Curves.easeOutCubic);
  }

  Widget _glassBtn(IconData icon, VoidCallback onTap) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white12),
        boxShadow: [BoxShadow(
          color: Colors.black.withOpacity(0.2), blurRadius: 10)],
      ),
      child: Icon(icon, color: Colors.white, size: 18),
    ),
  );

  // ── VEHICLE LIST OVERLAY ──────────────────────────────────────────────────────
  Widget _buildVehicleListOverlay(List<VehicleModel> vehicles) {
    return Positioned.fill(
      child: GestureDetector(
        onTap: () => setState(() => _sidebarVisible = false),
        child: Container(
          color: Colors.black.withOpacity(0.55),
          child: Align(
            alignment: Alignment.topRight,
            child: GestureDetector(
              onTap: () {},
              child: SafeArea(
                child: Container(
                  margin: const EdgeInsets.only(
                    top: 70, right: 12, bottom: 100),
                  width: 200,
                  decoration: BoxDecoration(
                    color: _cardDark,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.white10),
                    boxShadow: [BoxShadow(
                      color: Colors.black.withOpacity(0.4),
                      blurRadius: 24)],
                  ),
                  child: Column(children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
                      child: Row(children: [
                        Text('Fleet (${vehicles.length})',
                          style: GoogleFonts.rajdhani(
                            color: Colors.white70, fontSize: 13,
                            fontWeight: FontWeight.w700, letterSpacing: 0.8)),
                        const Spacer(),
                        GestureDetector(
                          onTap: () =>
                            setState(() => _sidebarVisible = false),
                          child: const Icon(Icons.close_rounded,
                            color: Colors.white38, size: 18)),
                      ]),
                    ),
                    const Divider(height: 1, color: Colors.white10),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        itemCount: vehicles.length,
                        itemBuilder: (_, i) {
                          final v          = vehicles[i];
                          final isSelected = v.id == _activeId;
                          final vColor     = v.vehicleColor;
                          final s          = _states[v.id];
                          final displaySpeed =
                              s?.speed.toStringAsFixed(0) ?? '0';

                          return GestureDetector(
                            onTap: () {
                              _selectVehicle(v);
                              setState(() => _sidebarVisible = false);
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              margin: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                              decoration: BoxDecoration(
                                color: isSelected
                                  ? vColor.withOpacity(0.12)
                                  : Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isSelected
                                    ? vColor.withOpacity(0.4)
                                    : Colors.transparent),
                              ),
                              child: Row(children: [
                                Stack(children: [
                                  Icon(v.vehicleIcon,
                                    color: isSelected
                                      ? vColor : Colors.white38,
                                    size: 20),
                                  if (s?.isMoving ?? false)
                                    Positioned(
                                      right: 0, top: 0,
                                      child: AnimatedBuilder(
                                        animation: _pulseCtrl,
                                        builder: (_, __) => Container(
                                          width: 6, height: 6,
                                          decoration: BoxDecoration(
                                            color: _statusGreen.withOpacity(
                                              0.6 + 0.4 * _pulseCtrl.value),
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: _cardDark, width: 1),
                                          ),
                                        ),
                                      ),
                                    ),
                                ]),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                    children: [
                                      Text(v.displayName,
                                        style: TextStyle(
                                          color: isSelected
                                            ? vColor : Colors.white70,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis),
                                      Text('$displaySpeed km/h',
                                        style: const TextStyle(
                                          color: Colors.white30, fontSize: 9)),
                                    ],
                                  ),
                                ),
                                if (s?.isMoving ?? false)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: _statusGreen.withOpacity(0.15),
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Text('LIVE',
                                      style: TextStyle(
                                        color: _statusGreen,
                                        fontSize: 8,
                                        fontWeight: FontWeight.w800)),
                                  ),
                              ]),
                            ),
                          );
                        },
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── LIVE STATS ────────────────────────────────────────────────────────────────
  Widget _buildLiveStats(List<VehicleModel> vehicles) {
    final moving  = _states.values.where((s) => s.isMoving).length;
    final idle    = _states.values.where((s) => s.isIdle).length;
    final parked  = _states.values.where((s) => s.isParked).length;
    final offline = vehicles.where((v) => !v.isOnline).length;

    return Positioned(
      left: 12, bottom: 100,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: _cardMid.withOpacity(0.92),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white10),
          boxShadow: [BoxShadow(
            color: Colors.black.withOpacity(0.3), blurRadius: 20)],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('FLEET STATUS',
              style: GoogleFonts.rajdhani(
                color: Colors.white30, fontSize: 8,
                fontWeight: FontWeight.w700, letterSpacing: 1.5)),
            const SizedBox(height: 6),
            _statRow(Icons.directions_car_rounded,
              'Moving',  '$moving',  _statusGreen),
            const SizedBox(height: 4),
            _statRow(Icons.pause_circle_rounded,
              'Idle',    '$idle',    _statusOrange),
            const SizedBox(height: 4),
            _statRow(Icons.local_parking_rounded,
              'Parked',  '$parked',  _accentBlue),
            const SizedBox(height: 4),
            _statRow(Icons.wifi_off_rounded,
              'Offline', '$offline', Colors.white30),
          ],
        ),
      ),
    );
  }

  Widget _statRow(IconData icon, String label, String val, Color color) =>
    Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, color: color, size: 11),
      const SizedBox(width: 5),
      Text(label,
        style: const TextStyle(color: Colors.white38, fontSize: 9)),
      const SizedBox(width: 6),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
          color: color.withOpacity(0.15),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(val, style: TextStyle(
          color: color, fontSize: 9, fontWeight: FontWeight.bold)),
      ),
    ]);

  // ═══════════════════════════════════════════════════════════════════════════
  //  BOTTOM PANEL — GPS-focused, no fuel
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _buildBottomPanel(VehicleModel v, _VState? s) {
    final interp   = _interpolators[v.id];
    final speed    = s?.speed    ?? v.speed;
    final lastSeen = s?.lastSeen ?? v.lastUpdate;
    final heading  = interp?.currentHeading ?? s?.heading ?? v.heading;
    final vColor   = v.vehicleColor;
    final isMoving = s?.isMoving ?? false;
    final isIdle   = s?.isIdle   ?? false;
    final isParked = s?.isParked ?? false;

    // GPS quality
    final gpsOk       = v.gpsSignal;
    final satellites  = s?.gpsSatellites ?? 0;
    final accuracy    = s?.gpsAccuracy   ?? 0.0;

    // Distance & trip
    final todayKm    = s?.todayDistanceKm ?? 0.0;
    final totalKm    = s?.totalDistanceKm ?? 0.0;
    final sessionKm  = s?.distanceKm      ?? 0.0;
    final maxSpd     = s?.maxSpeedKmh     ?? 0.0;
    final stopCount  = s?.stopCount       ?? 0;

    final statusColor = isMoving ? _statusGreen
        : isIdle   ? _statusOrange
        : isParked ? _accentBlue
        : Colors.white30;
    final statusLabel = isMoving ? 'MOVING'
        : isIdle   ? 'IDLE'
        : isParked ? 'PARKED'
        : 'OFFLINE';
    final statusIcon  = isMoving ? Icons.speed_rounded
        : isIdle   ? Icons.pause_circle_outline_rounded
        : isParked ? Icons.local_parking_rounded
        : Icons.wifi_off_rounded;

    final loc = v.formattedLocation;

    return Positioned(
      bottom: 0, left: 0, right: 0,
      child: GestureDetector(
        onVerticalDragEnd: (d) {
          final vel = d.primaryVelocity ?? 0;
          if (vel < -200) setState(() => _panelExpanded = true);
          if (vel >  200) setState(() => _panelExpanded = false);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: _cardDark,
            borderRadius:
              const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(color: vColor.withOpacity(0.18)),
            boxShadow: [
              BoxShadow(
                color: vColor.withOpacity(0.12), blurRadius: 32,
                offset: const Offset(0, -10)),
              BoxShadow(
                color: Colors.black.withOpacity(0.5), blurRadius: 20),
            ],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [

            // ── Drag handle + collapsed summary ──────────────────────────
            GestureDetector(
              onTap: () =>
                setState(() => _panelExpanded = !_panelExpanded),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 14, 0, 10),
                child: Column(children: [
                  Container(
                    width: 40, height: 4,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [
                        vColor.withOpacity(0.5),
                        vColor.withOpacity(0.2)]),
                      borderRadius: BorderRadius.circular(10)),
                  ),
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(children: [
                      Icon(v.vehicleIcon, color: vColor, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(v.displayName,
                          style: GoogleFonts.rajdhani(
                            color: Colors.white, fontSize: 16,
                            fontWeight: FontWeight.w700),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis)),

                      // Status badge
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: statusColor.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: statusColor.withOpacity(0.4))),
                        child: Row(mainAxisSize: MainAxisSize.min,
                          children: [
                          Icon(statusIcon, color: statusColor, size: 11),
                          const SizedBox(width: 4),
                          if (isMoving)
                            AnimatedBuilder(
                              animation: _pulseCtrl,
                              builder: (_, __) => Container(
                                width: 4, height: 4,
                                margin: const EdgeInsets.only(right: 4),
                                decoration: BoxDecoration(
                                  color: statusColor.withOpacity(
                                    0.5 + 0.5 * _pulseCtrl.value),
                                  shape: BoxShape.circle),
                              ),
                            ),
                          Text(statusLabel,
                            style: GoogleFonts.rajdhani(
                              color: statusColor, fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8)),
                        ]),
                      ),
                      const SizedBox(width: 12),

                      // Live speed readout
                      ShaderMask(
                        shaderCallback: (r) => LinearGradient(
                          colors: isMoving
                            ? [_statusGreen, const Color(0xff00bcd4)]
                            : [Colors.white30, Colors.white70],
                        ).createShader(r),
                        child: Text(speed.toStringAsFixed(0),
                          style: GoogleFonts.orbitron(
                            color: Colors.white, fontSize: 26,
                            fontWeight: FontWeight.w900)),
                      ),
                      const SizedBox(width: 4),
                      Text('km/h', style: GoogleFonts.rajdhani(
                        color: Colors.white38, fontSize: 10)),
                    ]),
                  ),
                ]),
              ),
            ),

            // ── EXPANDED GPS DETAILS ──────────────────────────────────────
            if (_panelExpanded) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                child: Column(children: [

                  // Contact / POC row
                  if ((v.pocName ?? '').isNotEmpty ||
                      v.displayContact.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(children: [
                        if ((v.pocName ?? '').isNotEmpty) ...[
                          Icon(Icons.person_rounded, color: vColor, size: 13),
                          const SizedBox(width: 4),
                          Flexible(child: Text(v.pocName!,
                            style: GoogleFonts.rajdhani(
                              color: vColor, fontSize: 13,
                              fontWeight: FontWeight.w600),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis)),
                          const SizedBox(width: 12),
                        ],
                        if (v.displayContact.isNotEmpty) ...[
                          const Icon(Icons.phone_rounded,
                            color: Colors.white30, size: 12),
                          const SizedBox(width: 4),
                          Flexible(child: Text(v.displayContact,
                            style: GoogleFonts.rajdhani(
                              color: Colors.white30, fontSize: 12),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis)),
                        ],
                        const Spacer(),
                        const Icon(Icons.access_time_rounded,
                          color: Colors.white24, size: 11),
                        const SizedBox(width: 3),
                        Text(_timeAgo(lastSeen),
                          style: GoogleFonts.rajdhani(
                            color: Colors.white24, fontSize: 11)),
                      ]),
                    ),

                  // Divider
                  Container(
                    height: 1,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [
                        Colors.transparent,
                        vColor.withOpacity(0.3),
                        Colors.transparent,
                      ]),
                    ),
                  ),

                  // ── ROW 1: GPS signal · Satellites · Accuracy ───────────
                  Row(children: [
                    Expanded(child: _tile(
                      icon:  Icons.gps_fixed_rounded,
                      color: gpsOk ? _statusGreen : _statusRed,
                      label: 'GPS Signal',
                      value: gpsOk ? 'Strong' : 'Weak',
                      badge: gpsOk ? 'FIXED' : 'LOST',
                      warn:  !gpsOk,
                    )),
                    _vDiv(),
                    Expanded(child: _tile(
                      icon:  Icons.cell_tower_rounded,
                      color: satellites >= 6
                          ? _statusGreen
                          : satellites >= 3
                              ? _statusOrange
                              : _statusRed,
                      label: 'Satellites',
                      value: '$satellites',
                      badge: satellites >= 6
                          ? 'GOOD'
                          : satellites >= 3 ? 'OK' : 'LOW',
                      warn:  satellites < 3,
                    )),
                    _vDiv(),
                    Expanded(child: _tile(
                      icon:  Icons.my_location_rounded,
                      color: accuracy <= 10
                          ? _statusGreen
                          : accuracy <= 30
                              ? _statusOrange
                              : _statusRed,
                      label: 'Accuracy',
                      value: accuracy > 0
                          ? '±${accuracy.toStringAsFixed(0)}m'
                          : '—',
                      badge: accuracy <= 10
                          ? 'HIGH'
                          : accuracy <= 30 ? 'MED' : 'LOW',
                      warn:  accuracy > 30,
                    )),
                  ]),

                  const SizedBox(height: 10),

                  // ── ROW 2: Drive time · Today's km · Session km ─────────
                  ValueListenableBuilder<void>(
                    valueListenable: _driveTick,
                    builder: (_, __, ___) {
                      final dur = _states[v.id]?.driveTime ?? Duration.zero;
                      return Row(children: [
                        Expanded(child: _tile(
                          icon:  Icons.timer_rounded,
                          color: vColor,
                          label: 'Drive Time',
                          value: _fmtDur(dur),
                          badge: 'TODAY',
                        )),
                        _vDiv(),
                        Expanded(child: _tile(
                          icon:  Icons.today_rounded,
                          color: vColor,
                          label: 'Today Dist.',
                          value: '${todayKm.toStringAsFixed(1)} km',
                          badge: 'TODAY',
                        )),
                        _vDiv(),
                        Expanded(child: _tile(
                          icon:  Icons.route_rounded,
                          color: vColor,
                          label: 'Session',
                          value: '${sessionKm.toStringAsFixed(1)} km',
                          badge: 'TRIP',
                        )),
                      ]);
                    },
                  ),

                  const SizedBox(height: 10),

                  // ── ROW 3: Total odometer · Max speed · Stops ───────────
                  Row(children: [
                    Expanded(child: _tile(
                      icon:  Icons.speed_rounded,
                      color: _accentPurple,
                      label: 'Total Dist.',
                      value: totalKm > 0
                          ? '${(totalKm / 1000).toStringAsFixed(1)}k km'
                          : '0 km',
                      badge: 'ODO',
                    )),
                    _vDiv(),
                    Expanded(child: _tile(
                      icon:  Icons.flash_on_rounded,
                      color: maxSpd > 80 ? _statusRed : _statusOrange,
                      label: 'Max Speed',
                      value: '${maxSpd.toStringAsFixed(0)} km/h',
                      badge: 'PEAK',
                      warn:  maxSpd > 100,
                    )),
                    _vDiv(),
                    Expanded(child: _tile(
                      icon:  Icons.explore_rounded,
                      color: vColor,
                      label: 'Heading',
                      value: _headingLabel(heading),
                      badge: '${heading.toStringAsFixed(0)}°',
                    )),
                  ]),

                  const SizedBox(height: 12),

                  // ── Location row ─────────────────────────────────────────
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.04),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white10),
                    ),
                    child: Row(children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: vColor.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(9)),
                        child: Icon(Icons.location_on_rounded,
                          color: vColor, size: 13),
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(loc,
                        style: GoogleFonts.rajdhani(
                          color: Colors.white60, fontSize: 12),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis)),
                      GestureDetector(
                        onTap: () => _selectVehicle(v),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(colors: [
                              vColor.withOpacity(0.3),
                              vColor.withOpacity(0.1)]),
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color: vColor.withOpacity(0.4))),
                          child: Text('Focus',
                            style: GoogleFonts.rajdhani(
                              color: vColor, fontSize: 11,
                              fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ]),
                  ),

                  const SizedBox(height: 20),
                ]),
              ),
            ] else ...[
              const SizedBox(height: 8),
            ],
          ]),
        ),
      ),
    ).animate().slideY(
      begin: 1, end: 0,
      duration: 600.ms, curve: Curves.easeOutCubic);
  }

  // ── TILE WIDGET ───────────────────────────────────────────────────────────────
  Widget _tile({
    required IconData icon,
    required Color color,
    required String label,
    required String value,
    required String badge,
    bool warn = false,
  }) {
    return Column(children: [
      AnimatedBuilder(
        animation: _pulseCtrl,
        builder: (_, __) => Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: color.withOpacity(
              warn ? 0.1 + 0.05 * _pulseCtrl.value : 0.10),
            borderRadius: BorderRadius.circular(10),
            boxShadow: warn
              ? [BoxShadow(
                  color: color.withOpacity(
                    0.2 + 0.2 * _pulseCtrl.value),
                  blurRadius: 8)]
              : null,
          ),
          child: Icon(icon, color: color, size: 15),
        ),
      ),
      const SizedBox(height: 4),
      Text(value,
        style: GoogleFonts.rajdhani(
          color: Colors.white, fontSize: 12,
          fontWeight: FontWeight.w700),
        maxLines: 1, overflow: TextOverflow.ellipsis),
      Text(label,
        style: const TextStyle(color: Colors.white30, fontSize: 8),
        maxLines: 1),
      const SizedBox(height: 3),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
          color: color.withOpacity(0.12),
          borderRadius: BorderRadius.circular(5)),
        child: Text(badge,
          style: TextStyle(
            color: color, fontSize: 8,
            fontWeight: FontWeight.w800, letterSpacing: 0.5)),
      ),
    ]);
  }

  Widget _vDiv() => Container(
    width: 1, height: 52,
    margin: const EdgeInsets.symmetric(horizontal: 4),
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter, end: Alignment.bottomCenter,
        colors: [Colors.transparent, Colors.white10, Colors.transparent],
      ),
    ),
  );

  // ── VEHICLE ACTIONS ───────────────────────────────────────────────────────────
  void _selectVehicle(VehicleModel v) {
    final prev = _activeId;
    setState(() => _activeId = v.id);
    if (prev != null) _invalidateMarker(prev);
    _invalidateMarker(v.id);

    final interp = _interpolators[v.id];
    final s      = _states[v.id];
    final LatLng? pos =
        interp?.currentPos ??
        (s != null &&
            !_isInvalidCoord(s.position.latitude, s.position.longitude)
          ? s.position
          : (v.lat != null && v.lng != null &&
              !_isInvalidCoord(v.lat!, v.lng!))
            ? LatLng(v.lat!, v.lng!)
            : null);

    if (pos != null) {
      _mapController?.animateCamera(CameraUpdate.newCameraPosition(
        CameraPosition(
          target:  pos,
          zoom:    16,
          tilt:    45,
          bearing: interp?.currentHeading ?? s?.heading ?? 0)));
    }
  }

  void _centerAll(List<VehicleModel> vehicles) {
    final valid = <LatLng>[];
    for (final v in vehicles) {
      final interp = _interpolators[v.id];
      final s      = _states[v.id];
      final pos    = interp?.currentPos ??
          (s != null &&
              !_isInvalidCoord(s.position.latitude, s.position.longitude)
            ? s.position
            : (v.lat != null && v.lng != null &&
                !_isInvalidCoord(v.lat!, v.lng!))
              ? LatLng(v.lat!, v.lng!)
              : null);
      if (pos != null) valid.add(pos);
    }

    if (valid.isEmpty) {
      _mapController?.animateCamera(CameraUpdate.newCameraPosition(
        const CameraPosition(target: _worldCenter, zoom: _worldZoom)));
      return;
    }
    if (valid.length == 1) {
      _mapController?.animateCamera(CameraUpdate.newCameraPosition(
        CameraPosition(target: valid.first, zoom: 15)));
      return;
    }

    double minLat = 90, maxLat = -90, minLng = 180, maxLng = -180;
    for (final pos in valid) {
      minLat = math.min(minLat, pos.latitude);
      maxLat = math.max(maxLat, pos.latitude);
      minLng = math.min(minLng, pos.longitude);
      maxLng = math.max(maxLng, pos.longitude);
    }
    _mapController?.animateCamera(CameraUpdate.newLatLngBounds(
      LatLngBounds(
        southwest: LatLng(minLat - 0.05, minLng - 0.05),
        northeast: LatLng(maxLat + 0.05, maxLng + 0.05),
      ), 80,
    ));
  }

  void _applyPremiumDarkStyle(GoogleMapController c) {
    c.setMapStyle('''[
      {"elementType":"geometry","stylers":[{"color":"#080818"}]},
      {"elementType":"labels.icon","stylers":[{"visibility":"off"}]},
      {"elementType":"labels.text.fill","stylers":[{"color":"#6b8cba"}]},
      {"elementType":"labels.text.stroke","stylers":[{"color":"#080818"}]},
      {"featureType":"administrative","elementType":"geometry","stylers":[{"color":"#1a1a3a"},{"visibility":"simplified"}]},
      {"featureType":"administrative.country","elementType":"labels.text.fill","stylers":[{"color":"#9ecaff"}]},
      {"featureType":"administrative.province","elementType":"labels.text.fill","stylers":[{"color":"#748aab"}]},
      {"featureType":"administrative.locality","elementType":"labels.text.fill","stylers":[{"color":"#9bb5d0"}]},
      {"featureType":"landscape","elementType":"geometry","stylers":[{"color":"#0c0c20"}]},
      {"featureType":"landscape.natural","elementType":"geometry","stylers":[{"color":"#0a0a1c"}]},
      {"featureType":"poi","elementType":"geometry","stylers":[{"color":"#111128"}]},
      {"featureType":"poi","elementType":"labels.text.fill","stylers":[{"color":"#4a6080"}]},
      {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#0a1a20"}]},
      {"featureType":"poi.park","elementType":"labels.text.fill","stylers":[{"color":"#2a6040"}]},
      {"featureType":"road","elementType":"geometry","stylers":[{"color":"#1a2550"}]},
      {"featureType":"road","elementType":"geometry.stroke","stylers":[{"color":"#0f1830"}]},
      {"featureType":"road","elementType":"labels.text.fill","stylers":[{"color":"#8098c0"}]},
      {"featureType":"road.arterial","elementType":"geometry","stylers":[{"color":"#1e3060"}]},
      {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#1a4878"}]},
      {"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"color":"#0e2a4a"}]},
      {"featureType":"road.highway","elementType":"labels.text.fill","stylers":[{"color":"#60a8d8"}]},
      {"featureType":"road.local","elementType":"labels.text.fill","stylers":[{"color":"#5070a0"}]},
      {"featureType":"transit","elementType":"geometry","stylers":[{"color":"#12183a"}]},
      {"featureType":"transit.station","elementType":"labels.text.fill","stylers":[{"color":"#4a6890"}]},
      {"featureType":"water","elementType":"geometry","stylers":[{"color":"#060d1e"}]},
      {"featureType":"water","elementType":"labels.text.fill","stylers":[{"color":"#2a4870"}]},
      {"featureType":"water","elementType":"labels.text.stroke","stylers":[{"color":"#060d1e"}]}
    ]''');
  }

  // ── UTILS ─────────────────────────────────────────────────────────────────────
  double _haversine(LatLng a, LatLng b) {
    const r  = 6371.0;
    final dLat = _deg2rad(b.latitude  - a.latitude);
    final dLng = _deg2rad(b.longitude - a.longitude);
    final sl   = math.sin(dLat / 2);
    final sg   = math.sin(dLng / 2);
    final h    = sl * sl +
      math.cos(_deg2rad(a.latitude)) *
      math.cos(_deg2rad(b.latitude)) * sg * sg;
    return 2 * r * math.asin(math.sqrt(h));
  }

  double _deg2rad(double d) => d * math.pi / 180;

  String _headingLabel(double deg) {
    const dirs = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
    return dirs[((deg % 360) / 45).floor() % 8];
  }

  String _timeAgo(DateTime dt) {
    final d = DateTime.now().difference(dt);
    if (d.inSeconds < 10) return 'just now';
    if (d.inSeconds < 60) return '${d.inSeconds}s ago';
    if (d.inMinutes < 60) return '${d.inMinutes}m ago';
    return '${d.inHours}h ago';
  }

  String _fmtDur(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '${h}h ${m}m' : '${m}m ${s}s';
  }

  // ── DISPOSE ───────────────────────────────────────────────────────────────────
  @override
  void dispose() {
    _ticker?.dispose();
    _driveTimer?.cancel();
    _cameraTimer?.cancel();
    _pulseCtrl.dispose();
    _shimmerCtrl.dispose();
    _driveTick.dispose();
    _fleet?.setVehicleMovementHandler(null);
    super.dispose();
  }
}