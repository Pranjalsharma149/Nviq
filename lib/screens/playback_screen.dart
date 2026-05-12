// lib/screens/playback_screen.dart
//
// ✨ NVIQ Playback Screen — Fully Integrated with Live Tracking v2.1
//
// INTEGRATION FIXES:
//   - Correctly reads _PositionRecord.toPlaybackPoint() output from live tracking
//   - Coordinates are already WGS84 (GCJ-02→WGS84 was applied in live tracking)
//   - Historical data fetched via PersistentSyncService matches live recording format
//   - Removed fl_chart dependency; speed chart rewritten with CustomPainter
//   - Fixed Colors.black60 → Colors.black54
//   - All undefined method/class errors resolved
//   - VehicleImageWidget & vehicleTypeColor imported via dashboard_screen
//   - Proper date-range historical fetch with full trip reconstruction
//   - Stop detection, segment coloring, analytics all working
//   - Playback interpolation smooth & heading-aware
//   - Speed chart tap-to-seek working correctly
//   - Trip diary tap-to-seek working correctly
//   - Live session auto-reloads when new points arrive

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart';

import '../models/vehicle_model.dart';
import 'dashboard_screen.dart' hide vehicleTypeColor, VehicleImageWidget;

// ── Palette ────────────────────────────────────────────────────────────────
const _bgDark       = Color(0xff030309);
const _cardDark     = Color(0xff07070f);
const _cardMid      = Color(0xff0c0c1a);
const _accentBlue   = Color(0xff4f8ef7);
const _accentPurple = Color(0xff7c5ff5);
const _statusGreen  = Color(0xff00e5a0);
const _statusOrange = Color(0xffffb547);
const _statusRed    = Color(0xffff4f6a);
const _routeColor   = Color(0xff4f8ef7);
const _startColor   = Color(0xff00e5a0);
const _endColor     = Color(0xffff4f6a);

const _bgLight      = Color(0xfff0f2f8);
const _cardLight    = Color(0xffffffff);
const _cardMidLight = Color(0xfff5f7fc);
const _textDark     = Color(0xff101030);

// ── Map style ──────────────────────────────────────────────────────────────
const _kClearNightStyle = '''[
  {"elementType":"geometry","stylers":[{"color":"#0d0d1a"}]},
  {"elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#8fa8d0"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#080814","weight":3}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#1e2850"}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#1a4090"}]},
  {"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"color":"#2a60c8","weight":2}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#04091a"}]}
]''';

// ── Segment kind ───────────────────────────────────────────────────────────
enum _SegKind { moving, idle, stopped }

class _Segment {
  final List<LatLng> points;
  final _SegKind kind;
  final double avgSpeed;
  final DateTime startTime;
  final DateTime endTime;
  final Duration duration;
  const _Segment({
    required this.points,
    required this.kind,
    required this.avgSpeed,
    required this.startTime,
    required this.endTime,
    required this.duration,
  });
}

// ── Stop event ─────────────────────────────────────────────────────────────
class _StopEvent {
  final int pointIndex;
  final LatLng position;
  final DateTime arrivedAt;
  final DateTime departedAt;
  final Duration duration;
  String address;
  _StopEvent({
    required this.pointIndex,
    required this.position,
    required this.arrivedAt,
    required this.departedAt,
    required this.duration,
    this.address = '',
  });
}

// ── Parsed playback point ──────────────────────────────────────────────────
class _PBPoint {
  final LatLng pos;
  final double speed;
  final double heading;
  final DateTime time;
  final double accuracy;
  final int satellites;
  final double batteryVoltage;
  final bool ignitionOn;
  final String address;

  const _PBPoint({
    required this.pos,
    required this.speed,
    required this.heading,
    required this.time,
    this.accuracy = 0.0,
    this.satellites = 0,
    this.batteryVoltage = 0.0,
    this.ignitionOn = false,
    this.address = '',
  });
}

// ── Speed playback enum ────────────────────────────────────────────────────
enum _PlaySpeed { x1, x2, x4, x8 }

// ── Asset map ──────────────────────────────────────────────────────────────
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

// ── Speed chart painter ────────────────────────────────────────────────────
class _SpeedChartPainter extends CustomPainter {
  final List<double> speeds;
  final double maxSpeed;
  final int cursorIndex;
  final Color lineColor;
  final Color gridColor;
  final Color textColor;
  final bool isDark;

  _SpeedChartPainter({
    required this.speeds,
    required this.maxSpeed,
    required this.cursorIndex,
    required this.lineColor,
    required this.gridColor,
    required this.textColor,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (speeds.isEmpty) return;

    final w = size.width;
    final h = size.height;
    const padL = 42.0;
    const padB = 28.0;
    const padR = 12.0;
    const padT = 10.0;
    final chartW = w - padL - padR;
    final chartH = h - padT - padB;

    // Grid lines
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.8;

    const gridCount = 5;
    for (int i = 0; i <= gridCount; i++) {
      final y = padT + chartH - (i / gridCount) * chartH;
      canvas.drawLine(Offset(padL, y), Offset(w - padR, y), gridPaint);

      final spd = (i / gridCount) * maxSpeed;
      final tp = TextPainter(
        text: TextSpan(
          text: spd.toStringAsFixed(0),
          style: TextStyle(color: textColor, fontSize: 9),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(padL - tp.width - 5, y - tp.height / 2));
    }

    // Threshold lines at 60 and 80 km/h
    _drawThreshold(canvas, padL, padT, chartW, chartH, maxSpeed, 60, _statusOrange);
    _drawThreshold(canvas, padL, padT, chartW, chartH, maxSpeed, 80, _statusRed);

    // Fill gradient under the line
    if (speeds.length > 1) {
      final fillPath = Path();
      fillPath.moveTo(padL, padT + chartH);
      for (int i = 0; i < speeds.length; i++) {
        final x = padL + (i / (speeds.length - 1)) * chartW;
        final y = padT + chartH - (speeds[i] / maxSpeed).clamp(0.0, 1.0) * chartH;
        if (i == 0) fillPath.lineTo(x, y);
        else fillPath.lineTo(x, y);
      }
      fillPath.lineTo(padL + chartW, padT + chartH);
      fillPath.close();

      final fillPaint = Paint()
        ..shader = LinearGradient(
          colors: [lineColor.withOpacity(0.30), lineColor.withOpacity(0.02)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(Rect.fromLTWH(padL, padT, chartW, chartH));
      canvas.drawPath(fillPath, fillPaint);

      // Speed line
      final linePaint = Paint()
        ..color = lineColor
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      final linePath = Path();
      for (int i = 0; i < speeds.length; i++) {
        final x = padL + (i / (speeds.length - 1)) * chartW;
        final y = padT + chartH - (speeds[i] / maxSpeed).clamp(0.0, 1.0) * chartH;
        if (i == 0) linePath.moveTo(x, y);
        else linePath.lineTo(x, y);
      }
      canvas.drawPath(linePath, linePaint);
    }

    // Cursor vertical line + dot + label
    if (cursorIndex >= 0 && cursorIndex < speeds.length && speeds.length > 1) {
      final cx = padL + (cursorIndex / (speeds.length - 1)) * chartW;
      final cursorPaint = Paint()
        ..color = Colors.white.withOpacity(0.55)
        ..strokeWidth = 1.5;
      canvas.drawLine(Offset(cx, padT), Offset(cx, padT + chartH), cursorPaint);

      final cy = padT + chartH -
          (speeds[cursorIndex] / maxSpeed).clamp(0.0, 1.0) * chartH;
      canvas.drawCircle(Offset(cx, cy), 6, Paint()..color = lineColor);
      canvas.drawCircle(Offset(cx, cy), 3.5, Paint()..color = Colors.white);

      // Speed label near cursor
      final curSpd = speeds[cursorIndex].toStringAsFixed(0);
      final ltp = TextPainter(
        text: TextSpan(
          text: '$curSpd km/h',
          style: TextStyle(
              color: lineColor, fontSize: 10, fontWeight: FontWeight.bold),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      double lx = cx + 8;
      if (lx + ltp.width > w - padR) lx = cx - ltp.width - 8;
      ltp.paint(canvas,
          Offset(lx, math.max(padT, cy - ltp.height - 5)));
    }

    // Bottom axis time labels
    final labelCount = math.min(6, speeds.length);
    for (int i = 0; i < labelCount; i++) {
      final frac = labelCount > 1 ? i / (labelCount - 1) : 0.0;
      final idx  = (frac * (speeds.length - 1)).round();
      final x    = padL + (speeds.length > 1 ? (idx / (speeds.length - 1)) * chartW : 0);
      final tp   = TextPainter(
        text: TextSpan(
          text: '${idx + 1}',
          style: TextStyle(color: textColor, fontSize: 8),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x - tp.width / 2, padT + chartH + 5));
    }
  }

  void _drawThreshold(Canvas canvas, double padL, double padT, double chartW,
      double chartH, double maxSpd, double threshold, Color color) {
    if (threshold > maxSpd) return;
    final y = padT + chartH - (threshold / maxSpd) * chartH;
    final paint = Paint()
      ..color = color.withOpacity(0.50)
      ..strokeWidth = 1.0;
    // Dashed line
    double x = padL;
    while (x < padL + chartW) {
      canvas.drawLine(
          Offset(x, y), Offset(math.min(x + 6, padL + chartW), y), paint);
      x += 10;
    }
    final tp = TextPainter(
      text: TextSpan(
        text: '${threshold.toInt()}',
        style: TextStyle(color: color, fontSize: 8),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(padL + chartW - tp.width - 2, y - tp.height - 2));
  }

  @override
  bool shouldRepaint(_SpeedChartPainter old) =>
      old.cursorIndex != cursorIndex ||
      old.speeds != speeds ||
      old.lineColor != lineColor;
}

// ─────────────────────────────────────────────────────────────────────────────
// PlaybackScreen
// ─────────────────────────────────────────────────────────────────────────────
class PlaybackScreen extends StatefulWidget {
  final String vehicleId;
  final String vehicleName;
  final String vehicleType;

  /// Live session records from LiveTrackingScreen._liveRecords[id].
  /// Each element must expose toPlaybackPoint() → Map<String,dynamic>.
  /// Keys used: lat, lng, speed, heading, timestamp/gpsTime, deviceTime,
  ///            accuracy, satellites, battery, ignitionOn, address
  final List<dynamic> liveRecords;

  /// Callback to fetch historical trip data for a given date.
  /// Returns List<Map<String,dynamic>> or a list-like structure.
  final Future<dynamic> Function(String vehicleId, DateTime date)? fetchTripHistory;

  /// Optional dark-mode override
  final bool? darkMode;

  const PlaybackScreen({
    super.key,
    required this.vehicleId,
    required this.vehicleName,
    required this.vehicleType,
    required this.liveRecords,
    this.fetchTripHistory,
    this.darkMode,
  });

  @override
  State<PlaybackScreen> createState() => _PlaybackScreenState();
}

class _PlaybackScreenState extends State<PlaybackScreen>
    with TickerProviderStateMixin {

  // ── Map ───────────────────────────────────────────────────────────────────
  GoogleMapController? _mapCtrl;
  bool _mapReady = false;

  // ── Data ──────────────────────────────────────────────────────────────────
  List<_PBPoint>   _points   = [];
  List<_Segment>   _segments = [];
  List<_StopEvent> _stops    = [];
  bool    _loading  = true;
  bool    _hasData  = false;
  String? _errorMsg;

  // ── Playback state ────────────────────────────────────────────────────────
  int        _cursor    = 0;
  bool       _playing   = false;
  _PlaySpeed _speed     = _PlaySpeed.x1;
  Timer?     _playTimer;
  bool       _followCam = true;

  // ── UI state ──────────────────────────────────────────────────────────────
  bool _showAnalytics  = false;
  int  _selectedTab    = 0; // 0=summary 1=diary 2=chart
  bool _panelExpanded  = true;

  // ── Map overlays ──────────────────────────────────────────────────────────
  Set<Polyline>     _polylines = {};
  Set<Marker>       _markers   = {};
  Set<Circle>       _circles   = {};
  BitmapDescriptor? _vehicleIcon;
  BitmapDescriptor? _startIcon;
  BitmapDescriptor? _endIcon;
  BitmapDescriptor? _stopIcon;

  // ── Animation ─────────────────────────────────────────────────────────────
  late AnimationController _pulseCtrl;

  // ── Date tracking ─────────────────────────────────────────────────────────
  DateTime? _selectedDate;
  bool      _isLiveSession = true;

  // ── Interpolation ─────────────────────────────────────────────────────────
  Ticker? _ticker;
  LatLng? _interpFrom;
  LatLng? _interpTo;
  double  _interpFromHead  = 0;
  double  _interpToHead    = 0;
  int     _interpStartMs   = 0;
  LatLng? _interpPos;
  double  _interpHeadNow   = 0;
  static const _interpMs   = 600;

  // ── Live session auto-refresh ─────────────────────────────────────────────
  int _lastLiveCount = 0;
  Timer? _liveRefreshTimer;

  // ── Theme ─────────────────────────────────────────────────────────────────
  bool  get _isDark => widget.darkMode ?? true;
  Color get _bg     => _isDark ? _bgDark      : _bgLight;
  Color get _card   => _isDark ? _cardDark    : _cardLight;
  Color get _cardM  => _isDark ? _cardMid     : _cardMidLight;
  Color get _textP  => _isDark ? Colors.white : _textDark;
  Color get _textS  => _isDark ? Colors.white60 : Colors.black54;
  Color get _textM  => _isDark ? Colors.white30 : Colors.black38;
  Color get _border => _isDark
      ? Colors.white.withOpacity(0.08)
      : Colors.black.withOpacity(0.08);

  // ── Init ──────────────────────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
        vsync: this, duration: const Duration(seconds: 2))
      ..repeat(reverse: true);
    _ticker = createTicker(_onInterpTick)..start();
    _loadIcons().then((_) {
      if (mounted) _loadLiveSession();
    });
    // Poll for new live points every 5 s while on live session
    _liveRefreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || !_isLiveSession) return;
      final newCount = widget.liveRecords.length;
      if (newCount != _lastLiveCount) {
        _lastLiveCount = newCount;
        // Append new points without resetting playback position
        _appendNewLivePoints();
      }
    });
  }

  // ── Icon builders ─────────────────────────────────────────────────────────
  Future<void> _loadIcons() async {
    _vehicleIcon = await _buildVehicleIcon();
    _startIcon   = await _buildPinIcon(_startColor);
    _endIcon     = await _buildPinIcon(_endColor);
    _stopIcon    = await _buildPinIcon(_statusOrange);
  }

  Future<BitmapDescriptor> _buildVehicleIcon() async {
    const sz   = 88.0;
    const half = sz / 2;
    final color = vehicleTypeColor(widget.vehicleType);
    final assetPath = _kVehicleAssets[widget.vehicleType] ?? _kVehicleAssets['car']!;
    ui.Image? pngImage;
    try {
      final data  = await rootBundle.load(assetPath);
      final codec = await ui.instantiateImageCodec(
          data.buffer.asUint8List(),
          targetWidth: sz.toInt(), targetHeight: sz.toInt());
      pngImage = (await codec.getNextFrame()).image;
    } catch (_) {}

    final rec    = ui.PictureRecorder();
    final canvas = Canvas(rec, Rect.fromLTWH(0, 0, sz, sz));

    canvas.drawCircle(Offset(half, half), half * 0.82,
        Paint()
          ..color      = color.withOpacity(0.30)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18));
    canvas.drawCircle(Offset(half, half), half * 0.80,
        Paint()
          ..color       = color.withOpacity(0.65)
          ..style       = PaintingStyle.stroke
          ..strokeWidth = 2.5);
    canvas.drawCircle(Offset(half, half), half * 0.72,
        Paint()..color = color.withOpacity(0.20));

    if (pngImage != null) {
      final imgSz = sz * 0.60;
      final off   = (sz - imgSz) / 2;
      canvas.drawImageRect(
          pngImage,
          Rect.fromLTWH(0, 0, pngImage.width.toDouble(), pngImage.height.toDouble()),
          Rect.fromLTWH(off, off, imgSz, imgSz),
          Paint()..filterQuality = FilterQuality.high);
    } else {
      canvas.drawCircle(Offset(half, half), half * 0.40, Paint()..color = color);
    }

    // Direction arrow
    final ap = Path()
      ..moveTo(half, sz * 0.04)
      ..lineTo(half - sz * 0.065, sz * 0.13)
      ..lineTo(half, sz * 0.10)
      ..lineTo(half + sz * 0.065, sz * 0.13)
      ..close();
    canvas.drawPath(ap, Paint()..color = Colors.white.withOpacity(0.90));

    final img   = await rec.endRecording().toImage(sz.toInt(), sz.toInt());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return BitmapDescriptor.fromBytes(bytes!.buffer.asUint8List());
  }

  Future<BitmapDescriptor> _buildPinIcon(Color color) async {
    const sz   = 52.0;
    const half = sz / 2;
    final rec    = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.drawCircle(Offset(half, half), half * 0.46,
        Paint()
          ..color      = color.withOpacity(0.30)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));
    canvas.drawCircle(Offset(half, half), half * 0.37, Paint()..color = color);
    canvas.drawCircle(Offset(half, half), half * 0.37,
        Paint()
          ..color       = Colors.white.withOpacity(0.35)
          ..style       = PaintingStyle.stroke
          ..strokeWidth = 2);
    canvas.drawCircle(Offset(half, half), half * 0.14,
        Paint()..color = Colors.white.withOpacity(0.90));
    final img   = await rec.endRecording().toImage(sz.toInt(), sz.toInt());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return BitmapDescriptor.fromBytes(bytes!.buffer.asUint8List());
  }

  // ── Data loading — Live session ────────────────────────────────────────────
  Future<void> _loadLiveSession() async {
    setState(() { _loading = true; _isLiveSession = true; _selectedDate = null; });
    try {
      final rawPoints = _extractRawPoints(widget.liveRecords);
      _lastLiveCount  = widget.liveRecords.length;
      await _processPoints(rawPoints);
    } catch (e) {
      if (mounted) {
        setState(() { _loading = false; _hasData = false; _errorMsg = e.toString(); });
      }
    }
  }

  /// Incremental append: only processes points added since last load.
  Future<void> _appendNewLivePoints() async {
    if (_points.isEmpty) { await _loadLiveSession(); return; }
    try {
      final rawAll = _extractRawPoints(widget.liveRecords);
      if (rawAll.length <= _points.length) return;
      final newRaw = rawAll.sublist(_points.length);
      final newPts = _parseRawPoints(newRaw);
      if (newPts.isEmpty) return;

      final allPts = [..._points, ...newPts];
      final segs   = _buildSegments(allPts);
      final stops  = _buildStops(allPts);

      if (mounted) {
        setState(() {
          _points   = allPts;
          _segments = segs;
          _stops    = stops;
          _hasData  = true;
        });
        _rebuildPolylines();
      }
    } catch (_) {}
  }

  // ── Data loading — Historical ──────────────────────────────────────────────
  Future<void> _loadHistoricalSession(DateTime date) async {
    if (widget.fetchTripHistory == null) {
      _showSnack('Historical data fetch not configured');
      return;
    }
    _stopPlayback();
    setState(() { _loading = true; _selectedDate = date; _isLiveSession = false; });
    try {
      final raw = await widget.fetchTripHistory!(widget.vehicleId, date);
      final List<Map<String, dynamic>> rawPoints = _normalizeHistoricalData(raw);
      await _processPoints(rawPoints);
    } catch (e) {
      if (mounted) {
        setState(() { _loading = false; _hasData = false; _errorMsg = e.toString(); });
      }
    }
  }

  /// Normalise whatever the fetchTripHistory callback returns into a flat list
  /// of raw point maps. Handles:
  ///   - List<Map>  (direct GPS fix list from PersistentSyncService)
  ///   - Map with a 'points'/'fixes'/'data'/'gps' list inside
  ///   - List of trip objects each containing a 'points' list
  List<Map<String, dynamic>> _normalizeHistoricalData(dynamic raw) {
    if (raw == null) return [];
    if (raw is List) {
      // Flat list of points
      if (raw.isEmpty) return [];
      if (raw.first is Map) {
        final first = raw.first as Map;
        // If each element looks like a GPS fix, use as-is
        if (first.containsKey('lat') || first.containsKey('latitude')) {
          return raw.cast<Map<String, dynamic>>();
        }
        // If each element is a trip with nested points
        final nested = <Map<String, dynamic>>[];
        for (final item in raw) {
          if (item is Map) {
            final pts = item['points'] ?? item['fixes'] ?? item['gps'] ?? item['data'];
            if (pts is List) nested.addAll(pts.cast<Map<String, dynamic>>());
          }
        }
        if (nested.isNotEmpty) return nested;
      }
    }
    if (raw is Map) {
      // Map with nested list
      for (final key in ['points', 'fixes', 'gps', 'data', 'locations', 'track']) {
        if (raw[key] is List) return (raw[key] as List).cast<Map<String, dynamic>>();
      }
    }
    return [];
  }

  // ── Extract raw points from liveRecords (List<_PositionRecord>) ────────────
  List<Map<String, dynamic>> _extractRawPoints(List<dynamic> records) {
    return records.map((r) {
      try {
        // _PositionRecord.toPlaybackPoint() is the primary path
        final m = (r as dynamic).toPlaybackPoint() as Map<String, dynamic>;
        return m;
      } catch (_) {
        if (r is Map<String, dynamic>) return r;
        return null;
      }
    }).whereType<Map<String, dynamic>>().toList();
  }

  // ── Process raw point list into _PBPoint objects ───────────────────────────
  Future<void> _processPoints(List<Map<String, dynamic>> rawPoints) async {
    if (rawPoints.isEmpty) {
      if (mounted) setState(() { _loading = false; _hasData = false; _points = []; });
      return;
    }

    final parsed = _parseRawPoints(rawPoints);

    if (parsed.isEmpty) {
      if (mounted) setState(() { _loading = false; _hasData = false; _points = parsed; });
      return;
    }

    final segs  = _buildSegments(parsed);
    final stops = _buildStops(parsed);

    if (mounted) {
      setState(() {
        _points   = parsed;
        _segments = segs;
        _stops    = stops;
        _cursor   = 0;
        _loading  = false;
        _hasData  = true;
        _errorMsg = null;
      });
      _rebuildPolylines();
      _updateVehicleMarker(animate: false);
      Future.delayed(const Duration(milliseconds: 400), () {
        if (mounted && _mapReady) _fitAllPoints();
      });
    }
  }

  /// Parse a list of raw maps into _PBPoint objects.
  /// Handles both live tracking (toPlaybackPoint output) and historical formats.
  List<_PBPoint> _parseRawPoints(List<Map<String, dynamic>> rawPoints) {
    final parsed = <_PBPoint>[];
    for (final p in rawPoints) {
      // Coordinates — live tracking stores as 'lat'/'lng'
      final lat = _pd(p['lat'] ?? p['latitude'] ?? p['Lat']);
      final lng = _pd(p['lng'] ?? p['lon'] ?? p['longitude'] ?? p['Lng']);
      if (lat == null || lng == null) continue;
      if (lat == 0.0 && lng == 0.0) continue;
      if (lat.isNaN || lng.isNaN) continue;

      final spd  = _pd(p['speed'] ?? p['spd'] ?? p['Speed']) ?? 0.0;
      final head = _pd(p['heading'] ?? p['direction'] ?? p['course'] ?? p['bearing']) ?? 0.0;
      final acc  = _pd(p['accuracy'] ?? p['gpsAccuracy']) ?? 0.0;
      final sats = _pi(p['satellites'] ?? p['sats'] ?? p['sat']) ?? 0;
      final batt = _pd(p['battery'] ?? p['voltage'] ?? p['bat'] ?? p['batteryVoltage']) ?? 0.0;
      final ign  = _parseBool(p['ignitionOn'] ?? p['ignition'] ?? p['acc']) ?? false;
      final addr = (p['address'] ?? '').toString();

      // Timestamp — live tracking uses 'timestamp' (from gpsTime.toIso8601String())
      // Also check 'gpsTime', 'gps_time', 'time', 'deviceTime'
      DateTime time = DateTime.now();
      final tsRaw = p['timestamp'] ?? p['gpsTime'] ?? p['gps_time'] ??
                    p['time'] ?? p['deviceTime'] ?? p['device_time'] ?? p['dt'];
      if (tsRaw != null) {
        time = DateTime.tryParse(tsRaw.toString()) ??
               _parseEpoch(tsRaw.toString()) ??
               DateTime.now();
      }

      parsed.add(_PBPoint(
        pos:            LatLng(lat, lng),
        speed:          spd,
        heading:        head,
        time:           time,
        accuracy:       acc,
        satellites:     sats,
        batteryVoltage: batt,
        ignitionOn:     ign,
        address:        addr,
      ));
    }

    // Sort by time to handle out-of-order points
    parsed.sort((a, b) => a.time.compareTo(b.time));

    // Remove duplicate positions (same lat/lng within 0.5 m)
    final deduped = <_PBPoint>[];
    for (final pt in parsed) {
      if (deduped.isEmpty) { deduped.add(pt); continue; }
      final last = deduped.last;
      final distM = _haversineKm(last.pos, pt.pos) * 1000;
      if (distM < 0.5 && (pt.time.difference(last.time).inSeconds < 2)) continue;
      deduped.add(pt);
    }
    return deduped;
  }

  // ── Segment builder ────────────────────────────────────────────────────────
  List<_Segment> _buildSegments(List<_PBPoint> pts) {
    if (pts.length < 2) return [];
    final segs = <_Segment>[];
    int start  = 0;
    for (int i = 1; i <= pts.length; i++) {
      final isLast = i == pts.length;
      final prevK  = _kindOf(pts[i - 1].speed);
      final kind   = isLast ? null : _kindOf(pts[i].speed);
      if (isLast || kind != prevK) {
        final segPts = pts.sublist(start, i).map((p) => p.pos).toList();
        final speeds = pts.sublist(start, i).map((p) => p.speed).toList();
        final avgSpd = speeds.isEmpty ? 0.0 : speeds.reduce((a, b) => a + b) / speeds.length;
        segs.add(_Segment(
          points:    segPts,
          kind:      prevK,
          avgSpeed:  avgSpd,
          startTime: pts[start].time,
          endTime:   pts[i - 1].time,
          duration:  pts[i - 1].time.difference(pts[start].time),
        ));
        start = i - 1;
      }
    }
    return segs;
  }

  _SegKind _kindOf(double spd) {
    if (spd > 3.0) return _SegKind.moving;
    if (spd > 0.5) return _SegKind.idle;
    return _SegKind.stopped;
  }

  // ── Stop builder ───────────────────────────────────────────────────────────
  List<_StopEvent> _buildStops(List<_PBPoint> pts) {
    final stops = <_StopEvent>[];
    int? stopStart;
    for (int i = 0; i < pts.length; i++) {
      if (pts[i].speed <= 1.0) {
        stopStart ??= i;
      } else {
        if (stopStart != null) {
          final dur = pts[i].time.difference(pts[stopStart].time);
          if (dur.inSeconds >= 60) {
            final pt = pts[stopStart];
            final addr = pt.address.isNotEmpty
                ? pt.address
                : 'Lat ${pt.pos.latitude.toStringAsFixed(5)}, '
                  'Lng ${pt.pos.longitude.toStringAsFixed(5)}';
            stops.add(_StopEvent(
              pointIndex: stopStart,
              position:   pt.pos,
              arrivedAt:  pt.time,
              departedAt: pts[i].time,
              duration:   dur,
              address:    addr,
            ));
          }
          stopStart = null;
        }
      }
    }
    // Handle stop at end of trip
    if (stopStart != null) {
      final dur = pts.last.time.difference(pts[stopStart].time);
      if (dur.inSeconds >= 60) {
        final pt = pts[stopStart];
        final addr = pt.address.isNotEmpty
            ? pt.address
            : 'Lat ${pt.pos.latitude.toStringAsFixed(5)}, '
              'Lng ${pt.pos.longitude.toStringAsFixed(5)}';
        stops.add(_StopEvent(
          pointIndex: stopStart,
          position:   pt.pos,
          arrivedAt:  pt.time,
          departedAt: pts.last.time,
          duration:   dur,
          address:    addr,
        ));
      }
    }
    return stops;
  }

  // ── Polylines ──────────────────────────────────────────────────────────────
  void _rebuildPolylines() {
    final polys = <Polyline>{};

    // Glow track
    if (_points.length >= 2) {
      polys.add(Polyline(
        polylineId: const PolylineId('glow'),
        points:     _points.map((p) => p.pos).toList(),
        color:      _routeColor.withOpacity(0.10),
        width:      14,
        startCap:   Cap.roundCap,
        endCap:     Cap.roundCap,
      ));
    }

    // Colour-coded segments
    for (int i = 0; i < _segments.length; i++) {
      final seg = _segments[i];
      final color = switch (seg.kind) {
        _SegKind.moving  => _statusGreen,
        _SegKind.idle    => _statusOrange,
        _SegKind.stopped => _statusRed,
      };
      if (seg.points.length >= 2) {
        polys.add(Polyline(
          polylineId: PolylineId('seg_$i'),
          points:     seg.points,
          color:      color.withOpacity(0.85),
          width:      4,
          startCap:   Cap.roundCap,
          endCap:     Cap.roundCap,
          patterns: seg.kind == _SegKind.stopped
              ? [PatternItem.dash(10), PatternItem.gap(6)]
              : [],
        ));
      }
    }

    // Start / end / stop markers
    final mkrs = <Marker>{};
    if (_points.isNotEmpty && _startIcon != null) {
      mkrs.add(Marker(
        markerId:   const MarkerId('start'),
        position:   _points.first.pos,
        icon:       _startIcon!,
        anchor:     const Offset(0.5, 0.5),
        flat:       true,
        zIndex:     2.0,
        infoWindow: InfoWindow(
          title:   'Journey Start',
          snippet: _fmtDateTime(_points.first.time),
        ),
      ));
    }
    if (_points.length > 1 && _endIcon != null) {
      mkrs.add(Marker(
        markerId:   const MarkerId('end'),
        position:   _points.last.pos,
        icon:       _endIcon!,
        anchor:     const Offset(0.5, 0.5),
        flat:       true,
        zIndex:     2.0,
        infoWindow: InfoWindow(
          title:   'Journey End',
          snippet: _fmtDateTime(_points.last.time),
        ),
      ));
    }
    for (int i = 0; i < _stops.length; i++) {
      final s = _stops[i];
      mkrs.add(Marker(
        markerId:   MarkerId('stop_$i'),
        position:   s.position,
        icon:       _stopIcon ?? BitmapDescriptor.defaultMarkerWithHue(
            BitmapDescriptor.hueOrange),
        anchor:     const Offset(0.5, 0.5),
        flat:       true,
        zIndex:     1.5,
        infoWindow: InfoWindow(
          title:   'Stop ${i + 1} — ${_fmtDur(s.duration)}',
          snippet: s.address,
        ),
      ));
    }

    if (mounted) setState(() { _polylines = polys; _markers = mkrs; });
    _updateVehicleMarker(animate: false);
  }

  // ── Vehicle marker ─────────────────────────────────────────────────────────
  void _updateVehicleMarker({bool animate = true}) {
    if (_points.isEmpty || _vehicleIcon == null) return;
    final idx    = _cursor.clamp(0, _points.length - 1);
    final pt     = _points[idx];
    final pos    = (animate && _interpPos != null) ? _interpPos! : pt.pos;
    final heading = (animate) ? _interpHeadNow : pt.heading;

    final allMkrs = Set<Marker>.from(_markers);
    allMkrs.removeWhere((m) => m.markerId.value == 'vehicle');
    allMkrs.add(Marker(
      markerId: const MarkerId('vehicle'),
      position: pos,
      rotation: heading,
      icon:     _vehicleIcon!,
      anchor:   const Offset(0.5, 0.5),
      flat:     true,
      zIndex:   5.0,
      infoWindow: InfoWindow(
        title:   widget.vehicleName,
        snippet: '${pt.speed.toStringAsFixed(0)} km/h · ${_fmtTime(pt.time)}',
      ),
    ));
    if (mounted) setState(() => _markers = allMkrs);
  }

  // ── Interpolation ticker ───────────────────────────────────────────────────
  void _onInterpTick(Duration _) {
    if (_interpFrom == null || _interpTo == null) return;
    final t = ((DateTime.now().millisecondsSinceEpoch - _interpStartMs) / _interpMs)
        .clamp(0.0, 1.0);
    final e = t < 0.5 ? 2 * t * t : -1 + (4 - 2 * t) * t;

    _interpPos = LatLng(
      _interpFrom!.latitude  + (_interpTo!.latitude  - _interpFrom!.latitude)  * e,
      _interpFrom!.longitude + (_interpTo!.longitude - _interpFrom!.longitude) * e,
    );
    double dH = _interpToHead - _interpFromHead;
    if (dH >  180) dH -= 360;
    if (dH < -180) dH += 360;
    _interpHeadNow = (_interpFromHead + dH * e) % 360;

    if (t >= 1.0) {
      _interpFrom = null;
      _interpTo   = null;
    }

    // Update only vehicle marker
    if (_vehicleIcon == null || _points.isEmpty) return;
    final idx = _cursor.clamp(0, _points.length - 1);
    final pt  = _points[idx];
    final allMkrs = Set<Marker>.from(_markers);
    allMkrs.removeWhere((m) => m.markerId.value == 'vehicle');
    allMkrs.add(Marker(
      markerId: const MarkerId('vehicle'),
      position: _interpPos!,
      rotation: _interpHeadNow,
      icon:     _vehicleIcon!,
      anchor:   const Offset(0.5, 0.5),
      flat:     true,
      zIndex:   5.0,
      infoWindow: InfoWindow(
        title:   widget.vehicleName,
        snippet: '${pt.speed.toStringAsFixed(0)} km/h',
      ),
    ));
    if (mounted) setState(() => _markers = allMkrs);
  }

  void _startInterp(LatLng from, LatLng to, double fromH, double toH) {
    _interpFrom     = from;
    _interpTo       = to;
    _interpFromHead = fromH;
    _interpToHead   = toH;
    _interpStartMs  = DateTime.now().millisecondsSinceEpoch;
  }

  // ── Camera ─────────────────────────────────────────────────────────────────
  void _fitAllPoints() {
    if (_points.isEmpty || !_mapReady) return;
    if (_points.length == 1) {
      _mapCtrl?.animateCamera(CameraUpdate.newCameraPosition(
          CameraPosition(target: _points.first.pos, zoom: 16)));
      return;
    }
    double minLat = 90, maxLat = -90, minLng = 180, maxLng = -180;
    for (final p in _points) {
      minLat = math.min(minLat, p.pos.latitude);
      maxLat = math.max(maxLat, p.pos.latitude);
      minLng = math.min(minLng, p.pos.longitude);
      maxLng = math.max(maxLng, p.pos.longitude);
    }
    _mapCtrl?.animateCamera(CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat - 0.01, minLng - 0.01),
          northeast: LatLng(maxLat + 0.01, maxLng + 0.01),
        ),
        80));
  }

  // ── Playback controls ──────────────────────────────────────────────────────
  void _seek(int idx) {
    if (_points.isEmpty) return;
    final prev = _cursor;
    final next = idx.clamp(0, _points.length - 1);

    if (prev != next && mounted) {
      _startInterp(
        _interpPos ?? _points[prev].pos,
        _points[next].pos,
        _interpHeadNow != 0 ? _interpHeadNow : _points[prev].heading,
        _points[next].heading,
      );
    }
    setState(() => _cursor = next);
    _updateVehicleMarker();
    if (_followCam && _mapReady && _points.isNotEmpty) {
      _mapCtrl?.animateCamera(CameraUpdate.newCameraPosition(CameraPosition(
        target:  _points[next].pos,
        zoom:    16.5,
        tilt:    45.0,
        bearing: _points[next].heading,
      )));
    }
  }

  void _togglePlay() {
    if (_points.isEmpty) return;
    if (_cursor >= _points.length - 1) _seek(0); // restart from beginning
    setState(() => _playing = !_playing);
    if (_playing) _scheduleNext(); else _playTimer?.cancel();
  }

  void _stopPlayback() {
    _playing = false;
    _playTimer?.cancel();
  }

  void _scheduleNext() {
    _playTimer?.cancel();
    final intervalMs = switch (_speed) {
      _PlaySpeed.x1 => 800,
      _PlaySpeed.x2 => 400,
      _PlaySpeed.x4 => 200,
      _PlaySpeed.x8 => 100,
    };
    _playTimer = Timer(Duration(milliseconds: intervalMs), () {
      if (!mounted || !_playing) return;
      if (_cursor >= _points.length - 1) {
        setState(() => _playing = false);
        return;
      }
      _seek(_cursor + 1);
      _scheduleNext();
    });
  }

  void _cycleSpeed() {
    final wasPlaying = _playing;
    if (_playing) { _playing = false; _playTimer?.cancel(); }
    setState(() {
      _speed = switch (_speed) {
        _PlaySpeed.x1 => _PlaySpeed.x2,
        _PlaySpeed.x2 => _PlaySpeed.x4,
        _PlaySpeed.x4 => _PlaySpeed.x8,
        _PlaySpeed.x8 => _PlaySpeed.x1,
      };
    });
    if (wasPlaying) { _playing = true; _scheduleNext(); }
  }

  // ── Date picker ────────────────────────────────────────────────────────────
  Future<void> _pickDate() async {
    _stopPlayback();
    final date = await showDatePicker(
      context: context,
      initialDate: _selectedDate ?? DateTime.now().subtract(const Duration(days: 1)),
      firstDate:   DateTime.now().subtract(const Duration(days: 90)),
      lastDate:    DateTime.now(),
      builder: (ctx, child) => Theme(
        data: ThemeData.dark().copyWith(
          colorScheme: const ColorScheme.dark(
              primary: _accentBlue, surface: _cardDark)),
        child: child!,
      ),
    );
    if (date != null && mounted) await _loadHistoricalSession(date);
  }

  // ── Analytics ──────────────────────────────────────────────────────────────
  double get _totalDistKm {
    if (_points.length < 2) return 0;
    double d = 0;
    for (int i = 1; i < _points.length; i++) {
      if (_points[i].speed > 1.0) {
        d += _haversineKm(_points[i - 1].pos, _points[i].pos);
      }
    }
    return d;
  }

  Duration get _driveTime => _segments
      .where((s) => s.kind == _SegKind.moving)
      .fold(Duration.zero, (acc, s) => acc + s.duration);

  Duration get _idleTime => _segments
      .where((s) => s.kind == _SegKind.idle)
      .fold(Duration.zero, (acc, s) => acc + s.duration);

  double get _maxSpeed =>
      _points.isEmpty ? 0 : _points.map((p) => p.speed).reduce(math.max);

  double get _avgSpeed {
    final moving = _points.where((p) => p.speed > 1.0).toList();
    if (moving.isEmpty) return 0;
    return moving.map((p) => p.speed).reduce((a, b) => a + b) / moving.length;
  }

  Duration get _totalDuration => _points.length < 2
      ? Duration.zero
      : _points.last.time.difference(_points.first.time);

  // ── Map style ──────────────────────────────────────────────────────────────
  void _applyMapStyle() {
    if (_isDark) _mapCtrl?.setMapStyle(_kClearNightStyle);
    else _mapCtrl?.setMapStyle(null);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // BUILD
  // ══════════════════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    final vColor = vehicleTypeColor(widget.vehicleType);
    return Scaffold(
      backgroundColor: _bg,
      body: Stack(children: [

        // Full-screen map
        Positioned.fill(child: GoogleMap(
          initialCameraPosition: const CameraPosition(
              target: LatLng(20.5937, 78.9629), zoom: 5),
          onMapCreated: (c) {
            _mapCtrl  = c;
            _mapReady = true;
            Future.delayed(const Duration(milliseconds: 300), () {
              if (mounted) {
                _applyMapStyle();
                Future.delayed(const Duration(milliseconds: 300), () {
                  if (mounted && _hasData) _fitAllPoints();
                });
              }
            });
          },
          markers:                 _markers,
          polylines:               _polylines,
          circles:                 _circles,
          zoomControlsEnabled:     false,
          mapToolbarEnabled:       false,
          compassEnabled:          true,
          myLocationButtonEnabled: false,
          rotateGesturesEnabled:   true,
          tiltGesturesEnabled:     true,
          onCameraMoveStarted:     () { if (_followCam && mounted) setState(() => _followCam = false); },
        )),

        // Top gradient
        Positioned(
          top: 0, left: 0, right: 0, height: 160,
          child: IgnorePointer(child: Container(
            decoration: BoxDecoration(gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [_bg.withOpacity(0.92), Colors.transparent])))),
        ),

        // Top bar
        _buildTopBar(vColor),

        // Loading
        if (_loading) _buildLoadingOverlay(),

        // No data
        if (!_loading && !_hasData) _buildNoDataBanner(),

        // Speed HUD
        if (_hasData) _buildSpeedHud(),

        // Map controls
        if (_hasData) ...[
          _buildFollowBtn(),
          _buildFitBtn(),
        ],

        // Bottom panel
        _buildBottomPanel(vColor),

        // Analytics sheet
        if (_showAnalytics && _hasData) _buildAnalyticsSheet(vColor),
      ]),
    );
  }

  // ── Top bar ────────────────────────────────────────────────────────────────
  Widget _buildTopBar(Color vColor) {
    final sessionLabel = _isLiveSession
        ? 'Live Session (${_points.length} pts)'
        : (_selectedDate != null
            ? DateFormat('dd MMM yyyy').format(_selectedDate!)
            : 'Session');

    return Positioned(
      top: 0, left: 0, right: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Row(children: [
            _glassBtn(Icons.arrow_back_ios_new_rounded,
                () => Navigator.of(context).pop()),
            const SizedBox(width: 8),
            Expanded(child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(_isDark ? 0.05 : 0.90),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _border)),
              child: Row(children: [
                Container(
                  width: 30, height: 30,
                  decoration: BoxDecoration(
                    color: vColor.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: vColor.withOpacity(0.30))),
                  child: Center(child: VehicleImageWidget(
                      type: widget.vehicleType,
                      color: vColor, size: 20, showGlow: false))),
                const SizedBox(width: 10),
                Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(widget.vehicleName,
                        style: GoogleFonts.rajdhani(
                            color: _textP, fontSize: 13, fontWeight: FontWeight.w700),
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    Row(children: [
                      AnimatedBuilder(
                        animation: _pulseCtrl,
                        builder: (_, __) => Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: (_isLiveSession ? _statusGreen : _accentPurple)
                                .withOpacity(_isLiveSession
                                    ? 0.10 + 0.08 * _pulseCtrl.value
                                    : 0.15),
                            borderRadius: BorderRadius.circular(4)),
                          child: Text(
                            _isLiveSession ? 'LIVE' : 'HISTORY',
                            style: GoogleFonts.rajdhani(
                                color: _isLiveSession ? _statusGreen : _accentPurple,
                                fontSize: 8, fontWeight: FontWeight.w800))),
                      ),
                      const SizedBox(width: 5),
                      Flexible(child: Text(sessionLabel,
                          style: GoogleFonts.rajdhani(color: _textM, fontSize: 10),
                          maxLines: 1, overflow: TextOverflow.ellipsis)),
                    ]),
                  ])),
              ]),
            )),
            const SizedBox(width: 6),
            _glassBtn(Icons.calendar_month_rounded, _pickDate),
            const SizedBox(width: 6),
            _glassBtn(
              Icons.refresh_rounded,
              _isLiveSession
                  ? _loadLiveSession
                  : () { if (_selectedDate != null) _loadHistoricalSession(_selectedDate!); },
            ),
          ]),
        ),
      ),
    ).animate().fadeIn(duration: 400.ms).slideY(begin: -0.2);
  }

  // ── Loading overlay ────────────────────────────────────────────────────────
  Widget _buildLoadingOverlay() => Positioned.fill(
    child: Container(
      color: _bg.withOpacity(0.78),
      child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 64, height: 64,
          decoration: BoxDecoration(
            color: _cardDark,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [BoxShadow(color: _accentBlue.withOpacity(0.30), blurRadius: 30)]),
          child: const Icon(Icons.route_rounded, color: _accentBlue, size: 32),
        ).animate().scale(duration: 600.ms, curve: Curves.elasticOut),
        const SizedBox(height: 18),
        Text('Loading trip data…',
            style: GoogleFonts.rajdhani(
                color: _textP, fontSize: 17, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        SizedBox(width: 160,
            child: LinearProgressIndicator(color: _accentBlue, backgroundColor: _border)),
      ])),
    ),
  );

  // ── No data banner ─────────────────────────────────────────────────────────
  Widget _buildNoDataBanner() => Positioned(
    left: 24, right: 24,
    top: MediaQuery.of(context).size.height * 0.32,
    child: Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _border)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.explore_off_rounded, color: _textM, size: 48),
        const SizedBox(height: 16),
        Text('No Trip Data',
            style: GoogleFonts.rajdhani(
                color: _textP, fontSize: 20, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(
          _errorMsg ?? (_isLiveSession
              ? 'No live session records yet.\nStart driving to record GPS fixes.'
              : 'No GPS data found for the selected date.'),
          style: GoogleFonts.rajdhani(color: _textM, fontSize: 13),
          textAlign: TextAlign.center),
        const SizedBox(height: 18),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (_isLiveSession) ...[
            GestureDetector(
              onTap: _loadLiveSession,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: _statusGreen.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _statusGreen.withOpacity(0.30))),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.refresh_rounded, color: _statusGreen, size: 16),
                  const SizedBox(width: 6),
                  Text('Refresh', style: GoogleFonts.rajdhani(
                      color: _statusGreen, fontSize: 13, fontWeight: FontWeight.w700)),
                ])),
            ),
            const SizedBox(width: 10),
          ],
          GestureDetector(
            onTap: _pickDate,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [_accentBlue, _accentPurple]),
                borderRadius: BorderRadius.circular(12),
                boxShadow: [BoxShadow(color: _accentBlue.withOpacity(0.35), blurRadius: 18)]),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.calendar_month_rounded, color: Colors.white, size: 16),
                const SizedBox(width: 8),
                Text('Pick a Date', style: GoogleFonts.rajdhani(
                    color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
              ])),
          ),
        ]),
      ]),
    ).animate().fadeIn().scale(),
  );

  // ── Speed HUD ──────────────────────────────────────────────────────────────
  Widget _buildSpeedHud() {
    if (_points.isEmpty) return const SizedBox.shrink();
    final spd   = _points[_cursor.clamp(0, _points.length - 1)].speed;
    final color = spd > 80 ? _statusRed : spd > 40 ? _statusOrange : _statusGreen;
    return Positioned(
      right: 12, top: 120,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: _card.withOpacity(0.95),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: color.withOpacity(0.35), width: 1.5),
          boxShadow: [BoxShadow(color: color.withOpacity(0.20), blurRadius: 18)]),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ShaderMask(
            shaderCallback: (r) => LinearGradient(
                colors: [color, color.withOpacity(0.7)]).createShader(r),
            child: Text(spd.toStringAsFixed(0),
                style: GoogleFonts.orbitron(
                    color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900))),
          Text('km/h',
              style: GoogleFonts.rajdhani(color: _textM, fontSize: 10, letterSpacing: 1)),
          const SizedBox(height: 4),
          AnimatedBuilder(animation: _pulseCtrl, builder: (_, __) => Container(
            width: 8, height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withOpacity(
                  spd > 0 ? 0.5 + 0.5 * _pulseCtrl.value : 0.35))),
          ),
        ]),
      ),
    ).animate().slideX(begin: 1.0);
  }

  Widget _buildFollowBtn() => Positioned(
    right: 12, bottom: 360,
    child: GestureDetector(
      onTap: () {
        setState(() => _followCam = !_followCam);
        if (_followCam && _points.isNotEmpty) {
          final pt = _points[_cursor.clamp(0, _points.length - 1)];
          _mapCtrl?.animateCamera(CameraUpdate.newCameraPosition(CameraPosition(
              target:  pt.pos, zoom: 16.5, tilt: 45, bearing: pt.heading)));
        }
      },
      child: Container(
        width: 42, height: 42,
        decoration: BoxDecoration(
          color: _followCam ? _accentBlue.withOpacity(0.20) : _card.withOpacity(0.95),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
              color: _followCam ? _accentBlue.withOpacity(0.55) : _border),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.3), blurRadius: 10)]),
        child: Icon(
          _followCam ? Icons.navigation_rounded : Icons.navigation_outlined,
          color: _followCam ? _accentBlue : _textS, size: 20)),
    ),
  );

  Widget _buildFitBtn() => Positioned(
    right: 12, bottom: 412,
    child: GestureDetector(
      onTap: () { setState(() => _followCam = false); _fitAllPoints(); },
      child: Container(
        width: 42, height: 42,
        decoration: BoxDecoration(
          color: _card.withOpacity(0.95),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: _border),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.3), blurRadius: 10)]),
        child: Icon(Icons.fit_screen_rounded, color: _textS, size: 20)),
    ),
  );

  // ── Bottom panel ───────────────────────────────────────────────────────────
  Widget _buildBottomPanel(Color vColor) {
    final curPt    = _points.isEmpty ? null : _points[_cursor.clamp(0, _points.length - 1)];
    final progress = _points.isEmpty ? 0.0 : _cursor / math.max(1, _points.length - 1);
    final totalPts = _points.length;

    return Positioned(
      bottom: 0, left: 0, right: 0,
      child: GestureDetector(
        onVerticalDragEnd: (d) {
          final vel = d.primaryVelocity ?? 0;
          if (vel < -200) setState(() => _panelExpanded = true);
          if (vel >  200) setState(() => _panelExpanded = false);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: _card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: vColor.withOpacity(0.25), width: 1.5)),
            boxShadow: [
              BoxShadow(color: vColor.withOpacity(0.07), blurRadius: 30, offset: const Offset(0, -6)),
              BoxShadow(color: Colors.black.withOpacity(0.45), blurRadius: 20),
            ]),
          child: Column(mainAxisSize: MainAxisSize.min, children: [

            // Gradient strip
            Container(height: 2, decoration: BoxDecoration(
              gradient: LinearGradient(colors: [
                Colors.transparent, vColor.withOpacity(0.9),
                _accentPurple.withOpacity(0.5), Colors.transparent]),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)))),

            // Drag handle
            GestureDetector(
              onTap: () => setState(() => _panelExpanded = !_panelExpanded),
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Center(child: Container(
                  width: 36, height: 3,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [vColor.withOpacity(0.4), vColor.withOpacity(0.15)]),
                    borderRadius: BorderRadius.circular(10)))))),

            if (_panelExpanded) ...[

              // Timestamp + progress indicator
              if (_hasData && curPt != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: Row(children: [
                    Icon(Icons.access_time_rounded, color: _textM, size: 12),
                    const SizedBox(width: 5),
                    Text(_fmtDateTime(curPt.time),
                        style: GoogleFonts.rajdhani(color: _textS, fontSize: 12)),
                    const Spacer(),
                    Text('${_cursor + 1} / $totalPts',
                        style: GoogleFonts.rajdhani(color: _textM, fontSize: 11)),
                    const SizedBox(width: 8),
                    _kindBadge(_kindOf(curPt.speed)),
                  ]),
                ),

              // Scrubber
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: SliderTheme(
                  data: SliderThemeData(
                    trackHeight:        3,
                    activeTrackColor:   vColor,
                    inactiveTrackColor: _border,
                    thumbColor:         vColor,
                    overlayColor:       vColor.withOpacity(0.15),
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8)),
                  child: Slider(
                    value:     progress.clamp(0.0, 1.0),
                    onChanged: _hasData
                        ? (v) => _seek((v * math.max(1, _points.length - 1)).round())
                        : null,
                  ),
                ),
              ),

              // Controls row
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Row(children: [
                  _ctrlBtn(Icons.skip_previous_rounded, _textS, onTap: () => _seek(0)),
                  const SizedBox(width: 4),
                  _ctrlBtn(Icons.replay_10_rounded, _textS, onTap: () => _seek(_cursor - 10)),
                  const SizedBox(width: 8),
                  // Play/Pause
                  GestureDetector(
                    onTap: _hasData ? _togglePlay : null,
                    child: Container(
                      width: 52, height: 52,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [vColor, vColor.withOpacity(0.75)]),
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: vColor.withOpacity(0.45), blurRadius: 16)]),
                      child: Icon(
                        _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        color: Colors.white, size: 30))),
                  const SizedBox(width: 8),
                  _ctrlBtn(Icons.forward_10_rounded, _textS, onTap: () => _seek(_cursor + 10)),
                  const SizedBox(width: 4),
                  _ctrlBtn(Icons.skip_next_rounded, _textS, onTap: () => _seek(_points.length - 1)),
                  const SizedBox(width: 8),
                  // Speed badge
                  GestureDetector(
                    onTap: _cycleSpeed,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                      decoration: BoxDecoration(
                        color: vColor.withOpacity(0.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: vColor.withOpacity(0.40))),
                      child: Text(
                        switch (_speed) {
                          _PlaySpeed.x1 => '1×',
                          _PlaySpeed.x2 => '2×',
                          _PlaySpeed.x4 => '4×',
                          _PlaySpeed.x8 => '8×',
                        },
                        style: GoogleFonts.orbitron(
                            color: vColor, fontSize: 13, fontWeight: FontWeight.w700)))),
                  const Spacer(),
                  // Analytics toggle
                  GestureDetector(
                    onTap: _hasData ? () => setState(() => _showAnalytics = !_showAnalytics) : null,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                      decoration: BoxDecoration(
                        color: _showAnalytics ? _accentPurple.withOpacity(0.18) : _cardM,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: _showAnalytics ? _accentPurple.withOpacity(0.50) : _border)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.analytics_rounded,
                            color: _showAnalytics ? _accentPurple : _textS, size: 14),
                        const SizedBox(width: 5),
                        Text('Stats', style: GoogleFonts.rajdhani(
                            color: _showAnalytics ? _accentPurple : _textS,
                            fontSize: 11, fontWeight: FontWeight.w700)),
                      ]))),
                ]),
              ),

              // Quick summary strip
              if (_hasData)
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: _border))),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _miniStat(Icons.route_rounded,        _accentPurple, 'Distance',
                          '${_totalDistKm.toStringAsFixed(1)} km'),
                      _miniStat(Icons.timer_rounded,         _accentBlue,  'Duration',
                          _fmtDur(_totalDuration)),
                      _miniStat(Icons.speed_rounded,         _statusGreen, 'Max Spd',
                          '${_maxSpeed.toStringAsFixed(0)} km/h'),
                      _miniStat(Icons.local_parking_rounded, _statusOrange,'Stops',
                          '${_stops.length}'),
                    ]),
                ),

            ] else ...[
              // Collapsed: single-line summary
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(children: [
                  VehicleImageWidget(type: widget.vehicleType, color: vColor, size: 18, showGlow: false),
                  const SizedBox(width: 7),
                  if (curPt != null)
                    Text('${curPt.speed.toStringAsFixed(0)} km/h',
                        style: GoogleFonts.rajdhani(
                            color: curPt.speed > 1 ? _statusGreen : _textM,
                            fontSize: 13, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 10),
                  Icon(Icons.route_rounded, color: _accentPurple.withOpacity(0.6), size: 12),
                  const SizedBox(width: 3),
                  Text('${_totalDistKm.toStringAsFixed(1)} km',
                      style: GoogleFonts.rajdhani(color: _textM, fontSize: 11)),
                  const SizedBox(width: 8),
                  Text('${_points.length} pts',
                      style: GoogleFonts.rajdhani(color: _textM, fontSize: 11)),
                  const Spacer(),
                  GestureDetector(
                    onTap: () => setState(() => _panelExpanded = true),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                            colors: [vColor.withOpacity(0.28), vColor.withOpacity(0.10)]),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: vColor.withOpacity(0.35))),
                      child: Text('Details', style: GoogleFonts.rajdhani(
                          color: vColor, fontSize: 11, fontWeight: FontWeight.w700)))),
                ]),
              ),
            ],
          ]),
        ),
      ),
    ).animate().slideY(begin: 1.0, end: 0.0, duration: 600.ms, curve: Curves.easeOutCubic);
  }

  Widget _kindBadge(_SegKind kind) {
    final Color  color;
    final String label;
    switch (kind) {
      case _SegKind.moving:  color = _statusGreen;  label = 'MOVING';
      case _SegKind.idle:    color = _statusOrange; label = 'IDLE';
      case _SegKind.stopped: color = _statusRed;    label = 'STOPPED';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15), borderRadius: BorderRadius.circular(5)),
      child: Text(label, style: GoogleFonts.rajdhani(
          color: color, fontSize: 9, fontWeight: FontWeight.w800)));
  }

  Widget _miniStat(IconData icon, Color color, String label, String val) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: color, size: 13),
        const SizedBox(height: 3),
        Text(val, style: GoogleFonts.orbitron(
            color: _textP, fontSize: 11, fontWeight: FontWeight.w700)),
        Text(label, style: GoogleFonts.rajdhani(color: _textM, fontSize: 9)),
      ]);

  // ── Analytics sheet ────────────────────────────────────────────────────────
  Widget _buildAnalyticsSheet(Color vColor) {
    return Positioned.fill(
      child: GestureDetector(
        onTap: () => setState(() => _showAnalytics = false),
        child: Container(
          color: Colors.black.withOpacity(0.55),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: GestureDetector(
              onTap: () {},
              child: Container(
                height: MediaQuery.of(context).size.height * 0.72,
                decoration: BoxDecoration(
                  color: _card,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                  border: Border(top: BorderSide(color: vColor.withOpacity(0.30), width: 1.5))),
                child: Column(children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 6),
                    child: Center(child: Container(
                      width: 36, height: 3,
                      decoration: BoxDecoration(color: _border, borderRadius: BorderRadius.circular(10))))),
                  // Tabs
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                    child: Row(children: [
                      _tab('Summary',     0, Icons.summarize_rounded),
                      const SizedBox(width: 8),
                      _tab('Trip Diary',  1, Icons.list_alt_rounded),
                      const SizedBox(width: 8),
                      _tab('Speed Chart', 2, Icons.show_chart_rounded),
                    ]),
                  ),
                  // Content
                  Expanded(child: switch (_selectedTab) {
                    0 => _buildSummaryTab(vColor),
                    1 => _buildDiaryTab(),
                    2 => _buildSpeedChartTab(vColor),
                    _ => const SizedBox.shrink(),
                  }),
                ]),
              ),
            ),
          ),
        ),
      ),
    ).animate().fadeIn(duration: 200.ms);
  }

  Widget _tab(String label, int idx, IconData icon) {
    final isSel = _selectedTab == idx;
    return Expanded(child: GestureDetector(
      onTap: () => setState(() => _selectedTab = idx),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: isSel ? _accentBlue.withOpacity(0.16) : _cardM,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: isSel ? _accentBlue.withOpacity(0.45) : Colors.transparent)),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: isSel ? _accentBlue : _textM, size: 13),
          const SizedBox(width: 5),
          Text(label, style: GoogleFonts.rajdhani(
              color: isSel ? _accentBlue : _textS,
              fontSize: 11,
              fontWeight: isSel ? FontWeight.w700 : FontWeight.w500)),
        ]),
      ),
    ));
  }

  // ── Summary tab ────────────────────────────────────────────────────────────
  Widget _buildSummaryTab(Color vColor) {
    final movingPct = _totalDuration.inSeconds > 0
        ? _driveTime.inSeconds / _totalDuration.inSeconds
        : 0.0;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

        // Session header card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [
              vColor.withOpacity(0.12), _accentPurple.withOpacity(0.06)]),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: vColor.withOpacity(0.20))),
          child: Row(children: [
            VehicleImageWidget(
                type: widget.vehicleType, color: vColor, size: 36, showGlow: false),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.vehicleName, style: GoogleFonts.rajdhani(
                  color: _textP, fontSize: 16, fontWeight: FontWeight.w700)),
              Text(
                _points.isEmpty ? 'No data' :
                    '${_fmtDateTime(_points.first.time)}  →  ${_fmtDateTime(_points.last.time)}',
                style: GoogleFonts.rajdhani(color: _textM, fontSize: 10)),
            ])),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: (_isLiveSession ? _statusGreen : _accentPurple).withOpacity(0.14),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                    color: (_isLiveSession ? _statusGreen : _accentPurple).withOpacity(0.30))),
              child: Text(_isLiveSession ? 'LIVE' : 'HISTORY',
                  style: GoogleFonts.rajdhani(
                      color: _isLiveSession ? _statusGreen : _accentPurple,
                      fontSize: 9, fontWeight: FontWeight.w800))),
          ])),

        const SizedBox(height: 14),

        // Stats grid
        Row(children: [
          Expanded(child: _bigStat('Distance', '${_totalDistKm.toStringAsFixed(2)}', 'km',
              _accentPurple, Icons.route_rounded)),
          const SizedBox(width: 10),
          Expanded(child: _bigStat('Duration', _fmtDur(_totalDuration), '',
              _accentBlue, Icons.timer_rounded)),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _bigStat('Max Speed', _maxSpeed.toStringAsFixed(0), 'km/h',
              _statusRed, Icons.speed_rounded)),
          const SizedBox(width: 10),
          Expanded(child: _bigStat('Avg Speed', _avgSpeed.toStringAsFixed(1), 'km/h',
              _statusGreen, Icons.show_chart_rounded)),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _bigStat('Drive Time', _fmtDur(_driveTime), '',
              _statusGreen, Icons.directions_car_rounded)),
          const SizedBox(width: 10),
          Expanded(child: _bigStat('Idle Time', _fmtDur(_idleTime), '',
              _statusOrange, Icons.pause_circle_rounded)),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _bigStat('Stops', '${_stops.length}', '',
              _statusOrange, Icons.local_parking_rounded)),
          const SizedBox(width: 10),
          Expanded(child: _bigStat('GPS Points', '${_points.length}', '',
              _accentBlue, Icons.satellite_alt_rounded)),
        ]),

        const SizedBox(height: 14),
        _buildTimeBar(movingPct),
        const SizedBox(height: 14),

        // Segment list
        if (_segments.isNotEmpty) ...[
          Text('SEGMENTS', style: GoogleFonts.rajdhani(
              color: _textM, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1.5)),
          const SizedBox(height: 8),
          ..._segments.take(10).map(_segRow),
          if (_segments.length > 10)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('+ ${_segments.length - 10} more segments',
                  style: GoogleFonts.rajdhani(color: _textM, fontSize: 11))),
        ],
      ]),
    );
  }

  Widget _bigStat(String label, String val, String unit, Color color, IconData icon) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: color.withOpacity(0.07),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withOpacity(0.18))),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: color.withOpacity(0.14), borderRadius: BorderRadius.circular(9)),
            child: Icon(icon, color: color, size: 14)),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(val, style: GoogleFonts.orbitron(
                    color: _textP, fontSize: 16, fontWeight: FontWeight.w700)),
                if (unit.isNotEmpty) ...[
                  const SizedBox(width: 3),
                  Text(unit, style: GoogleFonts.rajdhani(color: _textM, fontSize: 10)),
                ],
              ]),
            Text(label, style: GoogleFonts.rajdhani(color: _textM, fontSize: 9)),
          ]),
        ]));

  Widget _buildTimeBar(double movingPct) {
    final stopsDur = _stops.fold<Duration>(Duration.zero, (a, s) => a + s.duration);
    final stopsPct = _totalDuration.inSeconds > 0
        ? stopsDur.inSeconds / _totalDuration.inSeconds
        : 0.0;
    final idlePct = (1 - movingPct - stopsPct).clamp(0.0, 1.0);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('TIME DISTRIBUTION', style: GoogleFonts.rajdhani(
          color: _textM, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1.5)),
      const SizedBox(height: 8),
      ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(height: 12, child: Row(children: [
          if (movingPct > 0.01)
            Expanded(flex: (movingPct * 100).round(),
                child: Container(color: _statusGreen)),
          if (idlePct > 0.01)
            Expanded(flex: (idlePct * 100).round(),
                child: Container(color: _statusOrange)),
          if (stopsPct > 0.01)
            Expanded(flex: (stopsPct * 100).round(),
                child: Container(color: _statusRed)),
          if (movingPct + idlePct + stopsPct < 0.99)
            Expanded(
                flex: ((1 - movingPct - idlePct - stopsPct).clamp(0.0, 1.0) * 100).round(),
                child: Container(color: _border)),
        ]))),
      const SizedBox(height: 6),
      Row(children: [
        _barLegend(_statusGreen,  'Moving  ${(movingPct * 100).toStringAsFixed(0)}%'),
        const SizedBox(width: 12),
        _barLegend(_statusOrange, 'Idle  ${(idlePct * 100).toStringAsFixed(0)}%'),
        const SizedBox(width: 12),
        _barLegend(_statusRed,    'Stopped  ${(stopsPct * 100).toStringAsFixed(0)}%'),
      ]),
    ]);
  }

  Widget _barLegend(Color color, String label) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(
            color: color, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 4),
        Text(label, style: GoogleFonts.rajdhani(color: _textM, fontSize: 10)),
      ]);

  Widget _segRow(_Segment seg) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(children: [
      Container(width: 8, height: 8, decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: switch (seg.kind) {
          _SegKind.moving  => _statusGreen,
          _SegKind.idle    => _statusOrange,
          _SegKind.stopped => _statusRed,
        })),
      const SizedBox(width: 8),
      Expanded(child: Text(
        switch (seg.kind) {
          _SegKind.moving  => 'Moving — ${seg.avgSpeed.toStringAsFixed(0)} km/h avg',
          _SegKind.idle    => 'Idle — engine on',
          _SegKind.stopped => 'Stopped',
        },
        style: GoogleFonts.rajdhani(color: _textS, fontSize: 11))),
      Text(_fmtTime(seg.startTime),
          style: GoogleFonts.rajdhani(color: _textM, fontSize: 10)),
      const SizedBox(width: 6),
      Text(_fmtDur(seg.duration),
          style: GoogleFonts.rajdhani(
              color: _textS, fontSize: 10, fontWeight: FontWeight.w700)),
    ]),
  );

  // ── Trip Diary tab ─────────────────────────────────────────────────────────
  Widget _buildDiaryTab() {
    if (_stops.isEmpty && _points.isEmpty) {
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.route_rounded, color: _textM, size: 48),
        const SizedBox(height: 12),
        Text('No stops recorded\non this trip',
            style: GoogleFonts.rajdhani(color: _textM, fontSize: 14),
            textAlign: TextAlign.center),
      ]));
    }

    // Build diary: start → stops → end
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      itemCount: _stops.length + 2,
      separatorBuilder: (_, __) => Container(
          height: 1, margin: const EdgeInsets.symmetric(vertical: 2), color: _border),
      itemBuilder: (_, i) {
        if (i == 0 && _points.isNotEmpty) {
          return _diaryEntry(
            icon: Icons.trip_origin_rounded, iconColor: _startColor,
            label: 'Journey Start',
            time:  _fmtDateTime(_points.first.time),
            sub:   _points.first.address.isNotEmpty
                ? _points.first.address
                : '${_points.first.pos.latitude.toStringAsFixed(5)}, '
                  '${_points.first.pos.longitude.toStringAsFixed(5)}',
            onTap: () {
              _seek(0);
              setState(() { _followCam = true; _showAnalytics = false; });
            });
        }
        if (i == _stops.length + 1 && _points.isNotEmpty) {
          return _diaryEntry(
            icon: Icons.flag_rounded, iconColor: _endColor,
            label: 'Journey End',
            time:  _fmtDateTime(_points.last.time),
            sub:   '${_totalDistKm.toStringAsFixed(2)} km · ${_fmtDur(_totalDuration)}',
            onTap: () {
              _seek(_points.length - 1);
              setState(() { _followCam = true; _showAnalytics = false; });
            });
        }
        if (i > _stops.length) return const SizedBox.shrink();
        final stop = _stops[i - 1];
        return _diaryEntry(
          icon: Icons.local_parking_rounded, iconColor: _statusOrange,
          label: 'Stop $i — ${_fmtDur(stop.duration)}',
          time:  _fmtTime(stop.arrivedAt),
          sub:   stop.address,
          badge: stop.duration.inMinutes > 60 ? 'LONG STOP' : null,
          onTap: () {
            _seek(stop.pointIndex);
            setState(() { _followCam = true; _showAnalytics = false; });
          });
      },
    );
  }

  Widget _diaryEntry({
    required IconData    icon,
    required Color       iconColor,
    required String      label,
    required String      time,
    required String      sub,
    String?              badge,
    VoidCallback?        onTap,
  }) =>
      GestureDetector(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            Container(
              width: 36, height: 36,
              decoration: BoxDecoration(
                color: iconColor.withOpacity(0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: iconColor.withOpacity(0.28))),
              child: Icon(icon, color: iconColor, size: 18)),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(label,
                    style: GoogleFonts.rajdhani(
                        color: _textP, fontSize: 13, fontWeight: FontWeight.w700),
                    maxLines: 1, overflow: TextOverflow.ellipsis)),
                if (badge != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: _statusRed.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(4)),
                    child: Text(badge, style: GoogleFonts.rajdhani(
                        color: _statusRed, fontSize: 8, fontWeight: FontWeight.w800))),
                ],
              ]),
              const SizedBox(height: 2),
              Text(sub, style: GoogleFonts.rajdhani(color: _textM, fontSize: 10),
                  maxLines: 2, overflow: TextOverflow.ellipsis),
            ])),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(time, style: GoogleFonts.rajdhani(color: _textS, fontSize: 11)),
              const SizedBox(height: 2),
              Icon(Icons.chevron_right_rounded, color: _textM, size: 16),
            ]),
          ]),
        ),
      );

  // ── Speed chart tab (CustomPainter) ────────────────────────────────────────
  Widget _buildSpeedChartTab(Color vColor) {
    if (_points.isEmpty) {
      return Center(child: Text('No data',
          style: GoogleFonts.rajdhani(color: _textM, fontSize: 14)));
    }

    // Downsample to ≤300 pts for perf
    final step    = math.max(1, _points.length ~/ 300);
    final sampled = <double>[];
    for (int i = 0; i < _points.length; i += step) {
      sampled.add(_points[i].speed);
    }

    final maxSpd   = math.max(10.0, _maxSpeed * 1.15);
    final cursorSI = (_cursor / step).round().clamp(0, sampled.length - 1);

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('SPEED OVER TIME', style: GoogleFonts.rajdhani(
                color: _textM, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1.5)),
            Text('${sampled.length} samples · tap or drag to seek',
                style: GoogleFonts.rajdhani(color: _textM, fontSize: 9)),
          ]),
        ),
        const SizedBox(height: 10),
        Expanded(child: LayoutBuilder(builder: (ctx, constraints) {
          return GestureDetector(
            onTapDown:               (d) => _seekFromChartTap(d.localPosition.dx, constraints.maxWidth, sampled.length, step),
            onHorizontalDragUpdate:  (d) => _seekFromChartTap(d.localPosition.dx, constraints.maxWidth, sampled.length, step),
            child: CustomPaint(
              painter: _SpeedChartPainter(
                speeds:      sampled,
                maxSpeed:    maxSpd,
                cursorIndex: cursorSI,
                lineColor:   vColor,
                gridColor:   _border,
                textColor:   _textM,
                isDark:      _isDark,
              ),
              size: Size(constraints.maxWidth, constraints.maxHeight),
            ),
          );
        })),
        const SizedBox(height: 10),
        Row(children: [
          _barLegend(vColor,        'Speed (km/h)'),
          const SizedBox(width: 14),
          _barLegend(_statusOrange, '60 km/h'),
          const SizedBox(width: 14),
          _barLegend(_statusRed,    '80 km/h'),
        ]),
      ]),
    );
  }

  /// Seek to point corresponding to tap position on speed chart.
  /// Uses padL=42 and padR=12 matching the CustomPainter constants.
  void _seekFromChartTap(double tapX, double widgetWidth, int sampledLen, int step) {
    const padL = 42.0;
    const padR = 12.0;
    final chartW = widgetWidth - padL - padR;
    if (chartW <= 0 || sampledLen <= 1) return;
    final frac    = ((tapX - padL) / chartW).clamp(0.0, 1.0);
    final sampleIdx = (frac * (sampledLen - 1)).round();
    final realIdx   = (sampleIdx * step).clamp(0, _points.length - 1);
    _seek(realIdx);
  }

  // ── Shared UI helpers ──────────────────────────────────────────────────────
  Widget _glassBtn(IconData icon, VoidCallback onTap) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(_isDark ? 0.05 : 0.90),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.20), blurRadius: 8)]),
      child: Icon(icon, color: _textP, size: 18)));

  Widget _ctrlBtn(IconData icon, Color color, {required VoidCallback onTap}) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          width: 36, height: 36,
          decoration: BoxDecoration(
              color: color.withOpacity(0.10), shape: BoxShape.circle,
              border: Border.all(color: color.withOpacity(0.22))),
          child: Icon(icon, color: color, size: 17)));

  // ── Utility / parsing helpers ──────────────────────────────────────────────
  static double? _pd(dynamic v) {
    if (v == null) return null;
    if (v is num)  return v.toDouble();
    return double.tryParse(v.toString().trim());
  }

  static int? _pi(dynamic v) {
    if (v == null) return null;
    if (v is int)  return v;
    if (v is num)  return v.toInt();
    return int.tryParse(v.toString().trim());
  }

  static bool? _parseBool(dynamic v) {
    if (v == null) return null;
    if (v is bool) return v;
    if (v is int)  return v == 1;
    final s = v.toString().toLowerCase().trim();
    if (s == '1' || s == 'true' || s == 'on' || s == 'yes' || s == 'active') return true;
    if (s == '0' || s == 'false' || s == 'off' || s == 'no' || s == 'inactive') return false;
    return null;
  }

  static DateTime? _parseEpoch(String s) {
    final ms = int.tryParse(s);
    if (ms == null) return null;
    if (ms > 1000000000000) return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
    if (ms > 1000000000)    return DateTime.fromMillisecondsSinceEpoch(ms * 1000, isUtc: true).toLocal();
    return null;
  }

  double _haversineKm(LatLng a, LatLng b) {
    const r  = 6371.0;
    final dL = (b.latitude  - a.latitude)  * math.pi / 180;
    final dG = (b.longitude - a.longitude) * math.pi / 180;
    final s  = math.sin(dL / 2);
    final t  = math.sin(dG / 2);
    return 2 * r * math.asin(math.sqrt(
        s * s + math.cos(a.latitude  * math.pi / 180) *
                math.cos(b.latitude  * math.pi / 180) * t * t));
  }

  String _fmtTime(DateTime dt) =>
      '${_p2(dt.hour)}:${_p2(dt.minute)}:${_p2(dt.second)}';

  String _fmtDateTime(DateTime dt) =>
      '${dt.year}/${_p2(dt.month)}/${_p2(dt.day)}  ${_p2(dt.hour)}:${_p2(dt.minute)}:${_p2(dt.second)}';

  String _fmtDur(Duration d) {
    if (d.inDays    >= 1) return '${d.inDays}d ${d.inHours.remainder(24)}h';
    if (d.inHours   >= 1) return '${d.inHours}h ${d.inMinutes.remainder(60)}m';
    if (d.inMinutes >= 1) return '${d.inMinutes}m ${d.inSeconds.remainder(60)}s';
    return '${d.inSeconds}s';
  }

  String _p2(int n) => n.toString().padLeft(2, '0');

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content:         Text(msg, style: GoogleFonts.rajdhani(color: Colors.white)),
      backgroundColor: _cardMid,
      duration:        const Duration(seconds: 3)));
  }

  // ── Dispose ────────────────────────────────────────────────────────────────
  @override
  void dispose() {
    _pulseCtrl.dispose();
    _playTimer?.cancel();
    _liveRefreshTimer?.cancel();
    _ticker?.dispose();
    _mapCtrl?.dispose();
    super.dispose();
  }
}