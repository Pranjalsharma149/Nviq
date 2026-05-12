// lib/screens/trip_playback_screen.dart
//
// ╔══════════════════════════════════════════════════════════════════════════╗
// ║   NVIQ FLEET — TRIP PLAYBACK ENGINE  v4.0  PRODUCTION                  ║
// ║   Full-screen map, floating minimal controls, simple date chips         ║
// ╚══════════════════════════════════════════════════════════════════════════╝
//
// LAYOUT PHILOSOPHY:
//   - Map is ALWAYS full screen — nothing blocks it except thin floating strips
//   - Top: back button + vehicle name + date chips (Today, Yesterday, + calendar)
//   - Bottom: thin floating strip with play/pause, scrubber, speed, time only
//   - Segments: modal bottom sheet, opened via a small floating button
//   - Stats HUD: small top-left card, collapses when playing

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/vehicle_model.dart';
import '../providers/fleet_provider.dart';

// ── Palette ───────────────────────────────────────────────────────────────────
const _bgDark       = Color(0xff030309);
const _cardDark     = Color(0xff07070f);
const _cardMid      = Color(0xff0c0c1a);
const _accentBlue   = Color(0xff4f8ef7);
const _accentPurple = Color(0xff7c5ff5);
const _statusGreen  = Color(0xff00e5a0);
const _statusOrange = Color(0xffffb547);
const _statusRed    = Color(0xffff4f6a);

// ── Wanway GPS offset ─────────────────────────────────────────────────────────
const _kWanwayLatOffset = -0.003652;
const _kWanwayLngOffset =  0.002687;

// ── Vehicle type color ────────────────────────────────────────────────────────
Color _vehicleTypeColor(String? typeKey) => switch (typeKey) {
  'truck'     => const Color(0xffff6b6b),
  'van'       => const Color(0xff4ecdc4),
  'car'       => const Color(0xff4f8ef7),
  'bike'      => const Color(0xffffd93d),
  'auto'      => const Color(0xffff9f43),
  'bus'       => const Color(0xffa29bfe),
  'ambulance' => const Color(0xffff4f6a),
  'tractor'   => const Color(0xff55efc4),
  _           => const Color(0xff4f8ef7),
};

// ── Playback speed ────────────────────────────────────────────────────────────
enum _Speed { x1, x2, x4, x8 }
extension _SpeedExt on _Speed {
  String get label => switch (this) { _Speed.x1 => '1×', _Speed.x2 => '2×', _Speed.x4 => '4×', _Speed.x8 => '8×' };
  int get ms       => switch (this) { _Speed.x1 => 800,  _Speed.x2 => 400,  _Speed.x4 => 200,  _Speed.x8 => 100  };
  _Speed get next  => switch (this) { _Speed.x1 => _Speed.x2, _Speed.x2 => _Speed.x4, _Speed.x4 => _Speed.x8, _Speed.x8 => _Speed.x1 };
}

// ── GPS point ─────────────────────────────────────────────────────────────────
class _GpsPoint {
  final LatLng  position;
  final double  speedKmh;
  final double  heading;
  final DateTime time;
  final String? address;
  const _GpsPoint({ required this.position, required this.speedKmh, required this.heading, required this.time, this.address });
}

// ── Trip segment ──────────────────────────────────────────────────────────────
class _Seg {
  final bool     isDriving;
  final DateTime start;
  final DateTime end;
  final double   distKm;
  final double   avgSpd;
  final double   maxSpd;
  final String?  startAddr;
  final List<_GpsPoint> pts;
  const _Seg({ required this.isDriving, required this.start, required this.end, required this.distKm, required this.avgSpd, required this.maxSpd, this.startAddr, required this.pts });
  Duration get dur => end.difference(start);
}

// ── Coord validator ───────────────────────────────────────────────────────────
class _CoordVal {
  LatLng? validate(double lat, double lng) {
    if (lat.isNaN || lng.isNaN || (lat == 0 && lng == 0)) return null;
    if (lat < 6 || lat > 37.6 || lng < 68 || lng > 97.5) return null;
    return LatLng(lat, lng);
  }
}

// ── Kalman smoother ───────────────────────────────────────────────────────────
class _Kalman {
  double _lE = 0, _gE = 0, _lP = 1, _gP = 1;
  bool _init = false;
  LatLng update(LatLng raw, double acc) {
    final r = (acc > 0 ? acc : 20.0).clamp(5.0, 80.0);
    final R = r * r;
    if (!_init) { _lE = raw.latitude; _gE = raw.longitude; _lP = R; _gP = R; _init = true; return raw; }
    final pL = _lP + 0.5; final pG = _gP + 0.5;
    final kL = pL / (pL + R); final kG = pG / (pG + R);
    _lE += kL * (raw.latitude - _lE); _gE += kG * (raw.longitude - _gE);
    _lP = (1 - kL) * pL; _gP = (1 - kG) * pG;
    return LatLng(_lE, _gE);
  }
}

// ══════════════════════════════════════════════════════════════════════════════
class TripPlaybackScreen extends StatefulWidget {
  final String vehicleId;
  final String vehicleName;
  final String vehicleTypeKey;

  const TripPlaybackScreen({
    super.key,
    required this.vehicleId,
    required this.vehicleName,
    this.vehicleTypeKey = 'car',
  });

  @override
  State<TripPlaybackScreen> createState() => _TripPlaybackScreenState();
}

class _TripPlaybackScreenState extends State<TripPlaybackScreen>
    with TickerProviderStateMixin {

  // ── Map ───────────────────────────────────────────────────────────────────
  GoogleMapController? _mapCtrl;
  bool _mapReady = false;

  static const _kMapStyle = '''[
    {"elementType":"geometry","stylers":[{"color":"#0d0d1a"}]},
    {"elementType":"labels.icon","stylers":[{"visibility":"off"}]},
    {"elementType":"labels.text.fill","stylers":[{"color":"#8fa8d0"}]},
    {"elementType":"labels.text.stroke","stylers":[{"color":"#080814","weight":3}]},
    {"featureType":"administrative","elementType":"geometry","stylers":[{"color":"#1a1a30"}]},
    {"featureType":"landscape","elementType":"geometry","stylers":[{"color":"#0d0d1c"}]},
    {"featureType":"poi","elementType":"geometry","stylers":[{"color":"#121225"}]},
    {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#0a1a10"}]},
    {"featureType":"road","elementType":"geometry","stylers":[{"color":"#1e2850"}]},
    {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#1a4090"}]},
    {"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"color":"#2a60c8","weight":2}]},
    {"featureType":"water","elementType":"geometry","stylers":[{"color":"#04091a"}]}
  ]''';

  // ── Data ──────────────────────────────────────────────────────────────────
  List<_GpsPoint> _points   = [];
  List<_Seg>      _segments = [];
  bool   _loading = false;
  String? _error;

  // ── Date ──────────────────────────────────────────────────────────────────
  DateTime _selectedDate = DateTime.now();

  // Date chips: Today, Yesterday, 2 days ago, 3 days ago
  List<_DateChip> get _dateChips => [
    _DateChip('Today',       DateTime.now()),
    _DateChip('Yesterday',   DateTime.now().subtract(const Duration(days: 1))),
    _DateChip(_fmtShort(DateTime.now().subtract(const Duration(days: 2))), DateTime.now().subtract(const Duration(days: 2))),
    _DateChip(_fmtShort(DateTime.now().subtract(const Duration(days: 3))), DateTime.now().subtract(const Duration(days: 3))),
  ];

  // ── Playback ──────────────────────────────────────────────────────────────
  int    _idx       = 0;
  bool   _playing   = false;
  _Speed _speed     = _Speed.x1;
  Timer? _playTimer;

  // ── Map visuals ───────────────────────────────────────────────────────────
  Set<Marker>   _markers    = {};
  Set<Polyline> _polylines  = {};
  Set<Circle>   _stopCircles= {};
  BitmapDescriptor? _vehicleIcon;
  BitmapDescriptor? _startIcon;
  BitmapDescriptor? _endIcon;

  // ── Animations ────────────────────────────────────────────────────────────
  late AnimationController _pulseCtrl;

  // ── Computed stats ────────────────────────────────────────────────────────
  double get _totalKm    => _calcTotalKm();
  double get _maxSpd     => _points.isEmpty ? 0 : _points.map((p) => p.speedKmh).reduce(math.max);
  int    get _stopCount  => _segments.where((s) => !s.isDriving).length;
  Duration get _driveTime => _segments.where((s) => s.isDriving).fold(Duration.zero, (a, s) => a + s.dur);

  Color get _vColor => _vehicleTypeColor(widget.vehicleTypeKey);
  Color get _border => Colors.white.withOpacity(0.08);

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat(reverse: true);
    _loadIcons().then((_) => _fetchData(_selectedDate));
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _playTimer?.cancel();
    _mapCtrl?.dispose();
    super.dispose();
  }

  // ── Icons ─────────────────────────────────────────────────────────────────
  Future<void> _loadIcons() async {
    _vehicleIcon = await _buildVehicleIcon();
    _startIcon   = await _buildPinIcon(_statusGreen);
    _endIcon     = await _buildPinIcon(_statusRed);
  }

  Future<BitmapDescriptor> _buildVehicleIcon() async {
    const sz = 80.0;
    final rec = ui.PictureRecorder();
    final c   = Canvas(rec);
    final color = _vColor;
    c.drawCircle(const Offset(sz/2, sz/2), sz*0.38,
        Paint()..color = color.withOpacity(0.25)
               ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12));
    c.drawCircle(const Offset(sz/2, sz/2), sz*0.34,
        Paint()..color = color.withOpacity(0.55)
               ..style = PaintingStyle.stroke..strokeWidth = 2.5);
    c.drawCircle(const Offset(sz/2, sz/2), sz*0.30, Paint()..color = color);
    final ap = Path()
      ..moveTo(sz/2, sz*0.14)
      ..lineTo(sz/2 - sz*0.08, sz*0.30)
      ..lineTo(sz/2, sz*0.24)
      ..lineTo(sz/2 + sz*0.08, sz*0.30)
      ..close();
    c.drawPath(ap, Paint()..color = Colors.white.withOpacity(0.90));
    final img   = await rec.endRecording().toImage(sz.toInt(), sz.toInt());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return BitmapDescriptor.fromBytes(bytes!.buffer.asUint8List());
  }

  Future<BitmapDescriptor> _buildPinIcon(Color color) async {
    const sz = 40.0;
    final rec = ui.PictureRecorder();
    final c   = Canvas(rec);
    c.drawCircle(const Offset(sz/2, sz/2), sz*0.40, Paint()..color = color.withOpacity(0.25)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    c.drawCircle(const Offset(sz/2, sz/2), sz*0.33, Paint()..color = color);
    c.drawCircle(const Offset(sz/2, sz/2), sz*0.13, Paint()..color = Colors.white.withOpacity(0.85));
    final img   = await rec.endRecording().toImage(sz.toInt(), sz.toInt());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return BitmapDescriptor.fromBytes(bytes!.buffer.asUint8List());
  }

  // ── Data fetch ────────────────────────────────────────────────────────────
  Future<void> _fetchData(DateTime date) async {
    if (!mounted) return;
    setState(() { _loading = true; _error = null; _points = []; _segments = []; _polylines = {}; _markers = {}; _stopCircles = {}; });
    _stopPlayback();

    try {
      final fleet = context.read<FleetProvider>();
      final raw   = await fleet.fetchTripHistory(widget.vehicleId, date);
      if (!mounted) return;

      if (raw == null) { setState(() { _loading = false; _error = 'No data for ${_fmtDate(date)}'; }); return; }
      final points = _parsePoints(raw);
      if (points.length < 2) { setState(() { _loading = false; _error = 'No GPS track for ${_fmtDate(date)}'; }); return; }

      final segs = _buildSegments(points);
      setState(() { _points = points; _segments = segs; _loading = false; _idx = 0; });
      _buildPolylines();
      _buildStopCircles();
      _updateMarker(0);
      _fitBounds();
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = 'Error: $e'; });
    }
  }

  List<_GpsPoint> _parsePoints(dynamic raw) {
    final validator = _CoordVal();
    final kalman    = _Kalman();
    final rawList   = <Map<String, dynamic>>[];

    if (raw is List) {
      rawList.addAll(raw.map((e) => Map<String, dynamic>.from(e as Map)));
    } else if (raw is Map) {
      final m = Map<String, dynamic>.from(raw as Map);
      if (m['points'] is List) rawList.addAll((m['points'] as List).map((e) => Map<String, dynamic>.from(e as Map)));
      else if (m['trips'] is List) {
        for (final t in m['trips'] as List) {
          final tm = Map<String, dynamic>.from(t as Map);
          if (tm['points'] is List) rawList.addAll((tm['points'] as List).map((e) => Map<String, dynamic>.from(e as Map)));
        }
      }
    }

    final result = <_GpsPoint>[];
    for (final p in rawList) {
      final rawLat = _dbl(p['lat'] ?? p['latitude']  ?? p['gpsLat']);
      final rawLng = _dbl(p['lng'] ?? p['lon']        ?? p['longitude'] ?? p['gpsLng']);
      if (rawLat == null || rawLng == null) continue;
      final valid  = validator.validate(rawLat + _kWanwayLatOffset, rawLng + _kWanwayLngOffset);
      if (valid == null) continue;
      final smoothed = kalman.update(valid, _dbl(p['accuracy'] ?? p['gpsAccuracy']) ?? 20.0);
      DateTime time  = DateTime.now();
      final tsRaw    = p['timestamp'] ?? p['gpsTime'] ?? p['time'] ?? p['datetime'];
      if (tsRaw != null) time = DateTime.tryParse(tsRaw.toString()) ?? time;
      result.add(_GpsPoint(
        position: smoothed,
        speedKmh: _dbl(p['speed'] ?? p['spd']) ?? 0.0,
        heading:  _dbl(p['heading'] ?? p['direction'] ?? p['course']) ?? 0.0,
        time:     time,
        address:  p['address']?.toString(),
      ));
    }
    result.sort((a, b) => a.time.compareTo(b.time));
    return result;
  }

  List<_Seg> _buildSegments(List<_GpsPoint> pts) {
    const stopThresh = 2.0;
    const minStopSec = 60;
    final segs = <_Seg>[];
    if (pts.isEmpty) return segs;
    int segStart = 0; bool inStop = false;
    for (int i = 1; i < pts.length; i++) {
      final slow = pts[i].speedKmh < stopThresh;
      final wasSlow = pts[i-1].speedKmh < stopThresh;
      if (!inStop && slow && wasSlow) {
        final dp = pts.sublist(segStart, i);
        if (dp.length >= 2) segs.add(_mkDriveSeg(dp));
        segStart = i - 1; inStop = true;
      } else if (inStop && !slow) {
        final sp = pts.sublist(segStart, i);
        if (sp.last.time.difference(sp.first.time).inSeconds >= minStopSec) segs.add(_mkStopSeg(sp));
        segStart = i; inStop = false;
      }
    }
    if (segStart < pts.length - 1) {
      final tail = pts.sublist(segStart);
      if (tail.length >= 2) { if (inStop) segs.add(_mkStopSeg(tail)); else segs.add(_mkDriveSeg(tail)); }
    }
    return segs;
  }

  _Seg _mkDriveSeg(List<_GpsPoint> pts) {
    double dist = 0;
    for (int i = 1; i < pts.length; i++) dist += _haversineKm(pts[i-1].position, pts[i].position);
    final speeds = pts.map((p) => p.speedKmh).toList();
    return _Seg(isDriving: true, start: pts.first.time, end: pts.last.time, distKm: dist,
        avgSpd: speeds.isEmpty ? 0 : speeds.reduce((a,b)=>a+b)/speeds.length,
        maxSpd: speeds.isEmpty ? 0 : speeds.reduce(math.max),
        startAddr: pts.first.address, pts: pts);
  }

  _Seg _mkStopSeg(List<_GpsPoint> pts) => _Seg(
    isDriving: false, start: pts.first.time, end: pts.last.time,
    distKm: 0, avgSpd: 0, maxSpd: 0, startAddr: pts.first.address, pts: pts);

  double _calcTotalKm() {
    double d = 0;
    for (int i = 1; i < _points.length; i++) d += _haversineKm(_points[i-1].position, _points[i].position);
    return d;
  }

  // ── Map visuals ───────────────────────────────────────────────────────────
  void _buildPolylines() {
    if (_points.length < 2) { setState(() => _polylines = {}); return; }
    final allPts = _points.map((p) => p.position).toList();
    setState(() {
      _polylines = {
        Polyline(polylineId: const PolylineId('glow'), points: allPts,
            color: _vColor.withOpacity(0.18), width: 12,
            startCap: Cap.roundCap, endCap: Cap.roundCap, jointType: JointType.round),
        Polyline(polylineId: const PolylineId('main'), points: allPts,
            color: _vColor.withOpacity(0.80), width: 5,
            startCap: Cap.roundCap, endCap: Cap.roundCap, jointType: JointType.round),
      };
    });
  }

  void _updatePlaybackPolylines() {
    if (_points.length < 2 || _idx < 1) return;
    final played    = _points.sublist(0, _idx + 1).map((p) => p.position).toList();
    final remaining = _points.sublist(_idx).map((p) => p.position).toList();
    setState(() {
      _polylines = {
        Polyline(polylineId: const PolylineId('dim'), points: _points.map((p) => p.position).toList(),
            color: Colors.white.withOpacity(0.10), width: 4),
        if (played.length >= 2) ...[
          Polyline(polylineId: const PolylineId('p_glow'), points: played,
              color: _vColor.withOpacity(0.22), width: 12,
              startCap: Cap.roundCap, endCap: Cap.roundCap, jointType: JointType.round),
          Polyline(polylineId: const PolylineId('p_main'), points: played,
              color: _vColor.withOpacity(0.90), width: 5,
              startCap: Cap.roundCap, endCap: Cap.roundCap, jointType: JointType.round),
        ],
      };
    });
  }

  void _buildStopCircles() {
    final circles = <Circle>{};
    int i = 0;
    for (final seg in _segments.where((s) => !s.isDriving && s.pts.isNotEmpty)) {
      circles.add(Circle(
        circleId:    CircleId('stop_$i'),
        center:      seg.pts.first.position,
        radius:      20,
        fillColor:   _statusOrange.withOpacity(0.22),
        strokeColor: _statusOrange.withOpacity(0.65),
        strokeWidth: 2,
      ));
      i++;
    }
    setState(() => _stopCircles = circles);
  }

  void _updateMarker(int idx) {
    if (_points.isEmpty || idx >= _points.length) return;
    final pt = _points[idx];
    final ms = <Marker>{};
    if (_vehicleIcon != null) {
      ms.add(Marker(markerId: const MarkerId('vehicle'), position: pt.position,
          icon: _vehicleIcon!, anchor: const Offset(0.5, 0.5),
          flat: true, rotation: pt.heading, zIndex: 3.0));
    }
    if (_startIcon != null && _points.isNotEmpty) {
      ms.add(Marker(markerId: const MarkerId('start'), position: _points.first.position,
          icon: _startIcon!, anchor: const Offset(0.5, 0.5), flat: true, zIndex: 2.0,
          infoWindow: InfoWindow(title: 'Start', snippet: _fmtTime(_points.first.time))));
    }
    if (_endIcon != null && _points.isNotEmpty && idx >= _points.length - 2) {
      ms.add(Marker(markerId: const MarkerId('end'), position: _points.last.position,
          icon: _endIcon!, anchor: const Offset(0.5, 0.5), flat: true, zIndex: 2.0,
          infoWindow: InfoWindow(title: 'End', snippet: _fmtTime(_points.last.time))));
    }
    setState(() => _markers = ms);
  }

  void _fitBounds() {
    if (_points.isEmpty || !_mapReady) return;
    double minLat = 90, maxLat = -90, minLng = 180, maxLng = -180;
    for (final p in _points) {
      minLat = math.min(minLat, p.position.latitude);
      maxLat = math.max(maxLat, p.position.latitude);
      minLng = math.min(minLng, p.position.longitude);
      maxLng = math.max(maxLng, p.position.longitude);
    }
    _mapCtrl?.animateCamera(CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat - 0.01, minLng - 0.01),
          northeast: LatLng(maxLat + 0.01, maxLng + 0.01),
        ), 60));
  }

  // ── Playback ──────────────────────────────────────────────────────────────
  void _togglePlay() {
    if (_playing) { _stopPlayback(); return; }
    if (_idx >= _points.length - 1) _seekTo(0);
    setState(() => _playing = true);
    _playTimer?.cancel();
    _playTimer = Timer.periodic(Duration(milliseconds: _speed.ms), (_) {
      if (!mounted) return;
      final next = _idx + 1;
      if (next >= _points.length) { _stopPlayback(); return; }
      _seekTo(next);
    });
  }

  void _stopPlayback() {
    _playTimer?.cancel();
    if (mounted) setState(() => _playing = false);
  }

  void _seekTo(int idx) {
    if (_points.isEmpty) return;
    final c = idx.clamp(0, _points.length - 1);
    setState(() => _idx = c);
    _updateMarker(c);
    _updatePlaybackPolylines();
    if (_playing) {
      _mapCtrl?.animateCamera(CameraUpdate.newCameraPosition(CameraPosition(
        target:  _points[c].position,
        zoom:    15.5,
        tilt:    45,
        bearing: _points[c].heading,
      )));
    }
  }

  void _cycleSpeed() {
    final was = _playing;
    if (was) _stopPlayback();
    setState(() => _speed = _speed.next);
    if (was) _togglePlay();
  }

  // ── Helpers ───────────────────────────────────────────────────────────────
  static double? _dbl(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString().trim());
  }

  static double _haversineKm(LatLng a, LatLng b) {
    const r = 6371.0;
    final dL = (b.latitude  - a.latitude)  * math.pi / 180;
    final dG = (b.longitude - a.longitude) * math.pi / 180;
    final s  = math.sin(dL / 2);
    final t  = math.sin(dG / 2);
    return 2 * r * math.asin(math.sqrt(s*s + math.cos(a.latitude*math.pi/180)*math.cos(b.latitude*math.pi/180)*t*t));
  }

  String _fmtDate(DateTime d) => DateFormat('MMM d, yyyy').format(d);
  String _fmtShort(DateTime d) => DateFormat('MMM d').format(d);
  String _fmtTime(DateTime d)  => DateFormat('HH:mm:ss').format(d);
  String _fmtTimeShort(DateTime d) => DateFormat('HH:mm').format(d);
  String _fmtDur(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    if (h > 0) return '${h}h ${m}m';
    return '${m}m';
  }
  bool _isSameDay(DateTime a, DateTime b) => a.year==b.year && a.month==b.month && a.day==b.day;

  Color _spdColor(double kmh) {
    if (kmh > 80) return _statusRed;
    if (kmh > 40) return _statusOrange;
    if (kmh > 0)  return _statusGreen;
    return Colors.white38;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // BUILD
  // ══════════════════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgDark,
      body: Stack(children: [

        // ── FULL SCREEN MAP ────────────────────────────────────────────────
        Positioned.fill(child: GoogleMap(
          initialCameraPosition: const CameraPosition(target: LatLng(20.5937, 78.9629), zoom: 5),
          onMapCreated: (ctrl) {
            _mapCtrl  = ctrl;
            _mapReady = true;
            ctrl.setMapStyle(_kMapStyle);
            Future.delayed(const Duration(milliseconds: 400), _fitBounds);
          },
          markers:                 _markers,
          polylines:               _polylines,
          circles:                 _stopCircles,
          myLocationEnabled:       false,
          myLocationButtonEnabled: false,
          zoomControlsEnabled:     false,
          mapToolbarEnabled:       false,
          compassEnabled:          true,
        )),

        // ── TOP GRADIENT ───────────────────────────────────────────────────
        Positioned(top: 0, left: 0, right: 0, height: 200,
          child: IgnorePointer(child: Container(
            decoration: BoxDecoration(gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [_bgDark.withOpacity(0.96), Colors.transparent]))))),

        // ── TOP BAR: back + vehicle + date chips ───────────────────────────
        _buildTopBar(),

        // ── STATS HUD (top left, small) ────────────────────────────────────
        if (_points.isNotEmpty && !_playing) _buildStatsHud(),

        // ── SEGMENTS FAB (right side, middle) ─────────────────────────────
        if (_points.isNotEmpty) _buildSegmentsFab(),

        // ── FIT BOUNDS FAB ─────────────────────────────────────────────────
        _buildFitFab(),

        // ── BOTTOM CONTROLS ────────────────────────────────────────────────
        _buildBottomControls(),

        // ── LOADING ────────────────────────────────────────────────────────
        if (_loading) _buildLoading(),
      ]),
    );
  }

  // ── Top bar ───────────────────────────────────────────────────────────────
  Widget _buildTopBar() {
    return Positioned(top: 0, left: 0, right: 0,
      child: SafeArea(bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

            // Row 1: back + vehicle name + calendar button
            Row(children: [
              _glassBtn(Icons.arrow_back_ios_new_rounded, () => Navigator.pop(context)),
              const SizedBox(width: 10),
              Expanded(child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.55),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _border),
                ),
                child: Row(children: [
                  Container(
                    width: 28, height: 28,
                    decoration: BoxDecoration(
                      color: _vColor.withOpacity(0.20),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(Icons.play_circle_rounded, color: _vColor, size: 16),
                  ),
                  const SizedBox(width: 9),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(widget.vehicleName,
                        style: GoogleFonts.rajdhani(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800),
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(_fmtDate(_selectedDate),
                        style: GoogleFonts.rajdhani(color: _vColor, fontSize: 10, fontWeight: FontWeight.w600)),
                  ])),
                  if (_points.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: _statusGreen.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: _statusGreen.withOpacity(0.35)),
                      ),
                      child: Text('${_points.length} pts',
                          style: GoogleFonts.rajdhani(color: _statusGreen, fontSize: 9, fontWeight: FontWeight.w700))),
                ]),
              )),
              const SizedBox(width: 8),
              // Calendar picker button
              GestureDetector(
                onTap: _pickDate,
                child: Container(
                  width: 42, height: 42,
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.55),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: _border),
                  ),
                  child: const Icon(Icons.calendar_month_rounded, color: Colors.white70, size: 18)),
              ),
            ]),

            const SizedBox(height: 8),

            // Row 2: Date chips — Today, Yesterday, date-2, date-3
            SizedBox(
              height: 38,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  ..._dateChips.map((chip) {
                    final isSel = _isSameDay(chip.date, _selectedDate);
                    return GestureDetector(
                      onTap: () {
                        setState(() => _selectedDate = chip.date);
                        _fetchData(chip.date);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        margin: const EdgeInsets.only(right: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: isSel ? _vColor.withOpacity(0.25) : Colors.black.withOpacity(0.55),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSel ? _vColor.withOpacity(0.65) : _border,
                            width: isSel ? 1.5 : 1.0,
                          ),
                        ),
                        child: Text(chip.label,
                          style: GoogleFonts.rajdhani(
                            color: isSel ? _vColor : Colors.white60,
                            fontSize: 12,
                            fontWeight: isSel ? FontWeight.w800 : FontWeight.w500,
                          )),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate:   DateTime.now().subtract(const Duration(days: 365)),
      lastDate:    DateTime.now(),
      builder: (ctx, child) => Theme(
        data: ThemeData.dark().copyWith(
          colorScheme: ColorScheme.dark(primary: _vColor, surface: _cardMid)),
        child: child!,
      ),
    );
    if (picked != null && mounted) {
      setState(() => _selectedDate = picked);
      _fetchData(picked);
    }
  }

  Widget _glassBtn(IconData icon, VoidCallback onTap) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: 42, height: 42,
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.55),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: _border),
      ),
      child: Icon(icon, color: Colors.white, size: 18),
    ),
  );

  // ── Stats HUD ─────────────────────────────────────────────────────────────
  Widget _buildStatsHud() => Positioned(
    left: 12, top: 145,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.70),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _hudRow(Icons.route_rounded,         _accentBlue,   '${_totalKm.toStringAsFixed(1)} km'),
        const SizedBox(height: 5),
        _hudRow(Icons.flash_on_rounded,      _statusOrange, '${_maxSpd.toStringAsFixed(0)} max'),
        const SizedBox(height: 5),
        _hudRow(Icons.access_time_rounded,   _accentPurple, _fmtDur(_driveTime)),
        const SizedBox(height: 5),
        _hudRow(Icons.local_parking_rounded, _statusRed,    '$_stopCount stops'),
      ]),
    ),
  );

  Widget _hudRow(IconData icon, Color color, String val) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, color: color, size: 11),
      const SizedBox(width: 5),
      Text(val, style: GoogleFonts.rajdhani(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600)),
    ],
  );

  // ── Segments FAB ──────────────────────────────────────────────────────────
  Widget _buildSegmentsFab() => Positioned(
    right: 12, top: 220,
    child: GestureDetector(
      onTap: _showSegmentsSheet,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.70),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _border),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.format_list_bulleted_rounded, color: _vColor, size: 16),
          const SizedBox(height: 3),
          Text('${_segments.length}', style: GoogleFonts.rajdhani(color: _vColor, fontSize: 10, fontWeight: FontWeight.w800)),
          Text('segs', style: GoogleFonts.rajdhani(color: Colors.white38, fontSize: 8)),
        ]),
      ),
    ),
  );

  // ── Fit bounds FAB ────────────────────────────────────────────────────────
  Widget _buildFitFab() => Positioned(
    right: 12, top: _points.isNotEmpty ? 298 : 145,
    child: GestureDetector(
      onTap: _fitBounds,
      child: Container(
        width: 40, height: 40,
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.70),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _border),
        ),
        child: const Icon(Icons.fit_screen_rounded, color: Colors.white70, size: 17),
      ),
    ),
  );

  // ── Bottom controls ───────────────────────────────────────────────────────
  Widget _buildBottomControls() {
    return Positioned(
      bottom: 0, left: 0, right: 0,
      child: Container(
        decoration: BoxDecoration(
          color: _cardDark.withOpacity(0.97),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          border: Border.all(color: _vColor.withOpacity(0.15)),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.6), blurRadius: 20)],
        ),
        child: SafeArea(top: false, child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: _points.isEmpty ? _buildEmptyStrip() : _buildPlayStrip(),
        )),
      ),
    );
  }

  Widget _buildEmptyStrip() {
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          const Icon(Icons.info_outline_rounded, color: _statusOrange, size: 14),
          const SizedBox(width: 8),
          Expanded(child: Text(_error!, style: GoogleFonts.rajdhani(color: Colors.white54, fontSize: 12))),
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(_loading ? 'Loading…' : 'Select a date to load trip data',
          style: GoogleFonts.rajdhani(color: Colors.white38, fontSize: 12)),
    );
  }

  Widget _buildPlayStrip() {
    final pt       = _points[_idx];
    final progress = _points.length <= 1 ? 0.0 : (_idx / (_points.length - 1)).clamp(0.0, 1.0);
    final spd      = pt.speedKmh;
    final spdColor = _spdColor(spd);

    return Column(mainAxisSize: MainAxisSize.min, children: [

      // Row 1: time + speed + current point info
      Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_fmtTime(pt.time),
              style: GoogleFonts.rajdhani(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
          if (pt.address != null)
            Text(pt.address!,
                style: GoogleFonts.rajdhani(color: Colors.white38, fontSize: 10),
                maxLines: 1, overflow: TextOverflow.ellipsis)
          else
            Text('${pt.position.latitude.toStringAsFixed(4)}, ${pt.position.longitude.toStringAsFixed(4)}',
                style: GoogleFonts.rajdhani(color: Colors.white30, fontSize: 10)),
        ])),
        const SizedBox(width: 10),
        // Speed readout
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(spd.toStringAsFixed(0),
              style: GoogleFonts.orbitron(color: spdColor, fontSize: 22, fontWeight: FontWeight.w900)),
          Text('km/h', style: GoogleFonts.rajdhani(color: Colors.white38, fontSize: 9)),
        ]),
      ]),

      const SizedBox(height: 6),

      // Row 2: scrubber
      SliderTheme(
        data: SliderThemeData(
          trackHeight:        2.5,
          activeTrackColor:   _vColor,
          inactiveTrackColor: Colors.white.withOpacity(0.12),
          thumbColor:         _vColor,
          overlayColor:       _vColor.withOpacity(0.12),
          thumbShape:         const RoundSliderThumbShape(enabledThumbRadius: 7),
        ),
        child: Slider(
          value:     progress,
          onChanged: (val) {
            _stopPlayback();
            _seekTo((val * (_points.length - 1)).round());
          },
        ),
      ),

      // Row 3: start time, index, end time
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(_fmtTimeShort(_points.first.time), style: GoogleFonts.rajdhani(color: Colors.white30, fontSize: 10)),
          Text('${_idx + 1} / ${_points.length}', style: GoogleFonts.rajdhani(color: Colors.white54, fontSize: 10)),
          Text(_fmtTimeShort(_points.last.time), style: GoogleFonts.rajdhani(color: Colors.white30, fontSize: 10)),
        ]),
      ),

      const SizedBox(height: 8),

      // Row 4: controls
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        // Rewind 10
        _ctrlBtn(Icons.replay_10_rounded, Colors.white54, () => _seekTo(_idx - 10)),
        const SizedBox(width: 10),
        // Step back
        _ctrlBtn(Icons.skip_previous_rounded, Colors.white38, () => _seekTo(_idx - 1)),
        const SizedBox(width: 14),
        // Play/Pause (main button)
        GestureDetector(
          onTap: _togglePlay,
          child: AnimatedBuilder(animation: _pulseCtrl, builder: (_, __) => Container(
            width: 54, height: 54,
            decoration: BoxDecoration(
              color: _vColor,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: _vColor.withOpacity(0.30 + 0.15 * _pulseCtrl.value), blurRadius: 14)],
            ),
            child: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: Colors.white, size: 28),
          )),
        ),
        const SizedBox(width: 14),
        // Step forward
        _ctrlBtn(Icons.skip_next_rounded, Colors.white38, () => _seekTo(_idx + 1)),
        const SizedBox(width: 10),
        // Forward 10
        _ctrlBtn(Icons.forward_10_rounded, Colors.white54, () => _seekTo(_idx + 10)),
        const SizedBox(width: 16),
        // Speed button
        GestureDetector(
          onTap: _cycleSpeed,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _vColor.withOpacity(0.15),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _vColor.withOpacity(0.40)),
            ),
            child: Text(_speed.label,
                style: GoogleFonts.orbitron(color: _vColor, fontSize: 14, fontWeight: FontWeight.w700)),
          ),
        ),
      ]),

    ]);
  }

  Widget _ctrlBtn(IconData icon, Color color, VoidCallback onTap) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: 36, height: 36,
      decoration: BoxDecoration(
        color: color.withOpacity(0.10),
        shape: BoxShape.circle,
        border: Border.all(color: color.withOpacity(0.22)),
      ),
      child: Icon(icon, color: color, size: 17),
    ),
  );

  // ── Segments modal sheet ───────────────────────────────────────────────────
  void _showSegmentsSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: _cardDark,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.55,
        minChildSize: 0.35,
        maxChildSize: 0.85,
        expand: false,
        builder: (_, scrollCtrl) => Column(children: [
          // Handle
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Container(width: 36, height: 3,
                decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(10))),
          ),
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Row(children: [
              Text('Trip Segments', style: GoogleFonts.rajdhani(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(color: _vColor.withOpacity(0.15), borderRadius: BorderRadius.circular(6), border: Border.all(color: _vColor.withOpacity(0.35))),
                child: Text('${_segments.length}', style: GoogleFonts.rajdhani(color: _vColor, fontSize: 11, fontWeight: FontWeight.w800))),
              const Spacer(),
              // Summary pills
              _miniPill(_fmtDur(_driveTime), _statusGreen),
              const SizedBox(width: 6),
              _miniPill('$_stopCount stops', _statusOrange),
            ]),
          ),
          Container(height: 1, color: Colors.white.withOpacity(0.07)),
          // Segment list
          Expanded(child: ListView.builder(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
            itemCount: _segments.length,
            itemBuilder: (_, i) => _buildSegCard(_segments[i], i),
          )),
        ]),
      ),
    );
  }

  Widget _miniPill(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withOpacity(0.12),
      borderRadius: BorderRadius.circular(7),
      border: Border.all(color: color.withOpacity(0.30)),
    ),
    child: Text(label, style: GoogleFonts.rajdhani(color: color, fontSize: 10, fontWeight: FontWeight.w700)),
  );

  Widget _buildSegCard(_Seg seg, int i) {
    final color = seg.isDriving ? _statusGreen : _statusOrange;
    final icon  = seg.isDriving ? Icons.directions_car_rounded : Icons.local_parking_rounded;
    final badge = seg.isDriving ? 'DRIVING' : 'PARKED';
    return GestureDetector(
      onTap: () {
        Navigator.pop(context);
        if (seg.pts.isNotEmpty) {
          final ptIdx = _points.indexWhere((p) => p.time == seg.pts.first.time);
          if (ptIdx >= 0) _seekTo(ptIdx);
          _mapCtrl?.animateCamera(CameraUpdate.newLatLng(seg.pts.first.position));
        }
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: _cardMid,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withOpacity(0.18)),
        ),
        child: Row(children: [
          // Icon
          Container(
            width: 40, height: 40,
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color.withOpacity(0.28)),
            ),
            child: Icon(icon, color: color, size: 18)),
          const SizedBox(width: 10),
          // Info
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(5)),
                child: Text(badge, style: TextStyle(color: color, fontSize: 8, fontWeight: FontWeight.w800))),
              const SizedBox(width: 6),
              Text('${_fmtTimeShort(seg.start)} → ${_fmtTimeShort(seg.end)}',
                  style: GoogleFonts.rajdhani(color: Colors.white54, fontSize: 10)),
            ]),
            const SizedBox(height: 4),
            if (seg.startAddr != null)
              Text(seg.startAddr!, style: GoogleFonts.rajdhani(color: Colors.white38, fontSize: 9),
                  maxLines: 1, overflow: TextOverflow.ellipsis)
            else
              Text('${seg.pts.length} GPS points', style: GoogleFonts.rajdhani(color: Colors.white30, fontSize: 9)),
          ])),
          // Duration + distance
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(_fmtDur(seg.dur),
                style: GoogleFonts.orbitron(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(seg.isDriving ? '${seg.distKm.toStringAsFixed(1)} km' : '${seg.pts.length} pts',
                style: GoogleFonts.rajdhani(color: Colors.white38, fontSize: 10)),
          ]),
        ]),
      ),
    );
  }

  // ── Loading ───────────────────────────────────────────────────────────────
  Widget _buildLoading() => Positioned.fill(
    child: Container(
      color: Colors.black.withOpacity(0.50),
      child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 68, height: 68,
          decoration: BoxDecoration(
            color: _vColor.withOpacity(0.20),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _vColor.withOpacity(0.40)),
          ),
          child: Icon(Icons.radar_rounded, color: _vColor, size: 34)),
        const SizedBox(height: 16),
        Text('Loading trip…', style: GoogleFonts.rajdhani(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(_fmtDate(_selectedDate), style: GoogleFonts.rajdhani(color: _vColor, fontSize: 12)),
        const SizedBox(height: 20),
        SizedBox(width: 160, child: LinearProgressIndicator(
            color: _vColor, backgroundColor: Colors.white.withOpacity(0.08))),
      ])),
    ),
  );
}

// ── Date chip model ───────────────────────────────────────────────────────────
class _DateChip {
  final String   label;
  final DateTime date;
  const _DateChip(this.label, this.date);
}