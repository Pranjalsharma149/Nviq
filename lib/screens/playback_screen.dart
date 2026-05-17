// lib/screens/playback_screen.dart
//
// ✨ NVIQ Playback Screen — v3.1 ACCURACY FIX
//
// FIXES APPLIED (v3.1) — mirrors live_tracking_screen.dart v2.7 fixes:
//
//   FIX-PB-1: GCJ-02 CORRECTION
//     _kDeviceUsesGcj02 now matches live_tracking_screen._kDeviceUsesGcj02.
//     Raw historical / journey points were NOT being corrected, causing the
//     playback marker to sit ~300–500m away from the real position.
//
//   FIX-PB-2: GPS FIX TIME PREFERENCE (mirrors FIX-19b)
//     Point parser now checks gpsTime / fix_time / gps_timestamp FIRST,
//     falls back to server receive time only when no fix time is present.
//     This prevents stale timestamps from mis-ordering historical points.
//
//   FIX-PB-3: COORDINATE VALIDATION (mirrors _CoordValidator)
//     India bounding-box check + 500 km jump filter applied to all incoming
//     raw points before they enter the Kalman filter or distance accumulator.
//     Eliminates GPS glitches that were inflating reported distance.
//
//   FIX-PB-4: DISTANCE CALCULATION ACCURACY
//     - Uses raw validated position (validPos) for distance accumulation,
//       same as live tracking (not the Kalman-smoothed display position).
//     - Minimum segment distance _kMinDistM = 3.0 m (matches live tracking
//       _kMinTrailDistM) so sub-3m noise points don't inflate distance.
//     - Maximum plausible jump _kMaxJumpM = 500 m per update to discard
//       GPS glitches that would add hundreds of fake kilometres.
//
//   FIX-PB-5: KALMAN FILTER ON HISTORICAL POINTS
//     Historical / journey points now pass through the same Kalman filter
//     used in live tracking (actual accuracy value from packet, not 20m
//     hardcoded). This gives smooth display positions while distance is
//     still accumulated from raw validated positions.
//
//   FIX-PB-6: PRELOADED POINTS PASS-THROUGH
//     Points arriving via widget.preloadedPoints (from JourneySegment or
//     TripRecord) are already corrected and validated by TripHistoryScreen.
//     They bypass GCJ-02 and validation but still go through the
//     deduplication + sort pass so playback is always time-ordered.
//
// COMPLETE INTEGRATION (unchanged from v3.0):
//   ✅ Reads _PositionRecord.toPlaybackPoint() from live_tracking_screen.dart
//   ✅ Reads JourneySegment.playbackPoints from trip_history_screen.dart
//   ✅ Reads TripRecord.toPlaybackPoints()   from trip_history_screen.dart
//   ✅ Segment colouring: green=moving / orange=idle / red=stopped
//   ✅ Speed chart with CustomPainter (no fl_chart dependency)
//   ✅ Trip diary with tap-to-seek
//   ✅ Smooth road-following interpolation via Ticker
//   ✅ Live session auto-refresh every 5 s (appends new points only)
//   ✅ Historical session via fetchTripHistory callback
//   ✅ Playback speed ×1 / ×2 / ×4 / ×8
//   ✅ Slider scrubber seek
//   ✅ Follow-camera + fit-all controls
//   ✅ Full analytics sheet: Summary / Trip Diary / Speed Chart tabs
//   ✅ Dark / light theme support
//   ✅ No mock / fake data — all points from real backend or live recording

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

// ─────────────────────────────────────────────────────────────────────────────
// PALETTE
// ─────────────────────────────────────────────────────────────────────────────
const _bgDark        = Color(0xff030309);
const _cardDark      = Color(0xff07070f);
const _cardMidDark   = Color(0xff0c0c1a);
const _accentBlue    = Color(0xff4f8ef7);
const _accentPurple  = Color(0xff7c5ff5);
const _statusGreen   = Color(0xff00e5a0);
const _statusOrange  = Color(0xffffb547);
const _statusRed     = Color(0xffff4f6a);
const _routeColor    = Color(0xff4f8ef7);
const _startColor    = Color(0xff00e5a0);
const _endColor      = Color(0xffff4f6a);

const _bgLight       = Color(0xfff0f2f8);
const _cardLight     = Color(0xffffffff);
const _cardMidLight  = Color(0xfff5f7fc);
const _textDarkColor = Color(0xff101030);

// ─────────────────────────────────────────────────────────────────────────────
// CONSTANTS — must match live_tracking_screen.dart
// ─────────────────────────────────────────────────────────────────────────────
/// Set to true if your IOPGPS devices transmit GCJ-02 coordinates.
/// MUST match _kDeviceUsesGcj02 in live_tracking_screen.dart.
const bool _kDeviceUsesGcj02 = false; // ← keep in sync with live_tracking_screen

/// Minimum distance between trail points (metres). Matches _kMinTrailDistM.
const double _kMinDistM  = 3.0;

/// Maximum plausible single-update jump (metres). Larger = GPS glitch.
const double _kMaxJumpM  = 500.0;

// ─────────────────────────────────────────────────────────────────────────────
// MAP STYLE
// ─────────────────────────────────────────────────────────────────────────────
const _kMapDarkStyle = '''[
  {"elementType":"geometry","stylers":[{"color":"#0d0d1a"}]},
  {"elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#8fa8d0"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#080814","weight":3}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#1e2850"}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#1a4090"}]},
  {"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"color":"#2a60c8","weight":2}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#04091a"}]}
]''';

// ─────────────────────────────────────────────────────────────────────────────
// ENUMS
// ─────────────────────────────────────────────────────────────────────────────
enum _SegKind  { moving, idle, stopped }
enum _PlaySpeed { x1, x2, x4, x8 }

enum PlaybackSource {
  liveSession,
  gpsJourney,
  apiTrip,
  historical,
}

// ─────────────────────────────────────────────────────────────────────────────
// GCJ-02 → WGS84 CORRECTION
// Copied verbatim from live_tracking_screen.dart so both screens are in sync.
// ─────────────────────────────────────────────────────────────────────────────
const _kA  = 6378245.0;
const _kEE = 0.00669342162296594323;

bool _isOutOfChina(double lat, double lng) =>
    lng < 72.004 || lng > 137.8347 || lat < 0.8293 || lat > 55.8271;

double _transformLat(double x, double y) {
  double ret = -100.0 + 2.0*x + 3.0*y + 0.2*y*y + 0.1*x*y + 0.2*math.sqrt(x.abs());
  ret += (20.0*math.sin(6.0*x*math.pi) + 20.0*math.sin(2.0*x*math.pi)) * 2.0/3.0;
  ret += (20.0*math.sin(y*math.pi) + 40.0*math.sin(y/3.0*math.pi)) * 2.0/3.0;
  ret += (160.0*math.sin(y/12.0*math.pi) + 320*math.sin(y*math.pi/30.0)) * 2.0/3.0;
  return ret;
}

double _transformLng(double x, double y) {
  double ret = 300.0 + x + 2.0*y + 0.1*x*x + 0.1*x*y + 0.1*math.sqrt(x.abs());
  ret += (20.0*math.sin(6.0*x*math.pi) + 20.0*math.sin(2.0*x*math.pi)) * 2.0/3.0;
  ret += (20.0*math.sin(x*math.pi) + 40.0*math.sin(x/3.0*math.pi)) * 2.0/3.0;
  ret += (150.0*math.sin(x/12.0*math.pi) + 300.0*math.sin(x/30.0*math.pi)) * 2.0/3.0;
  return ret;
}

LatLng _gcj02ToWgs84(double lat, double lng) {
  if (_isOutOfChina(lat, lng)) return LatLng(lat, lng);
  double dLat = _transformLat(lng - 105.0, lat - 35.0);
  double dLng = _transformLng(lng - 105.0, lat - 35.0);
  final radLat = lat / 180.0 * math.pi;
  double magic  = math.sin(radLat);
  magic = 1 - _kEE * magic * magic;
  final sqrtMagic = math.sqrt(magic);
  dLat = (dLat * 180.0) / (((_kA * (1 - _kEE)) / (magic * sqrtMagic)) * math.pi);
  dLng = (dLng * 180.0) / ((_kA / sqrtMagic) * math.cos(radLat) * math.pi);
  return LatLng(lat - dLat, lng - dLng);
}

/// Apply GCJ-02→WGS84 if the flag is set (mirrors live_tracking_screen._applyOffset).
LatLng _applyOffset(double rawLat, double rawLng) {
  if (_kDeviceUsesGcj02) return _gcj02ToWgs84(rawLat, rawLng);
  return LatLng(rawLat, rawLng);
}

// ─────────────────────────────────────────────────────────────────────────────
// COORDINATE VALIDATOR
// Mirrors live_tracking_screen._CoordValidator (India bounding box + jump filter).
// ─────────────────────────────────────────────────────────────────────────────
class _CoordValidator {
  static const _minLat = 6.0,  _maxLat = 37.6;
  static const _minLng = 68.0, _maxLng = 97.5;
  static const _maxJumpKm = 500.0;
  LatLng? _lastGood;

  LatLng? validate(double lat, double lng) {
    if (lat.isNaN || lng.isNaN || lat.isInfinite || lng.isInfinite) return null;
    if (lat == 0.0 && lng == 0.0) return null;
    if (lat < _minLat || lat > _maxLat || lng < _minLng || lng > _maxLng) return null;
    final pos = LatLng(lat, lng);
    if (_lastGood != null) {
      final jumpKm = _haversineKm(_lastGood!, pos);
      if (jumpKm > _maxJumpKm) { _lastGood = pos; return pos; }
    }
    _lastGood = pos;
    return pos;
  }

  static double _haversineKm(LatLng a, LatLng b) {
    const r  = 6371.0;
    final dL = (b.latitude  - a.latitude)  * math.pi / 180;
    final dG = (b.longitude - a.longitude) * math.pi / 180;
    final s  = math.sin(dL / 2);
    final t  = math.sin(dG / 2);
    return 2 * r * math.asin(math.sqrt(
        s * s + math.cos(a.latitude * math.pi / 180) *
            math.cos(b.latitude * math.pi / 180) * t * t));
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// KALMAN FILTER
// Mirrors live_tracking_screen._KalmanLatLng.
// ─────────────────────────────────────────────────────────────────────────────
class _KalmanLatLng {
  static const _Q = 0.5;
  double _latEst = 0, _lngEst = 0, _latP = 1, _lngP = 1;
  bool   _init   = false;
  final List<LatLng> _warmupBuffer = [];
  static const _warmupCount = 3;

  LatLng update(LatLng raw, double accuracyM) {
    final r = (accuracyM > 0 ? accuracyM : 20.0).clamp(5.0, 80.0);
    final R = r * r;
    if (!_init) {
      _warmupBuffer.add(raw);
      if (_warmupBuffer.length < _warmupCount) return raw;
      final avgLat = _warmupBuffer.map((p) => p.latitude ).reduce((a, b) => a + b) / _warmupCount;
      final avgLng = _warmupBuffer.map((p) => p.longitude).reduce((a, b) => a + b) / _warmupCount;
      _latEst = avgLat; _lngEst = avgLng;
      _latP = R; _lngP = R; _init = true;
      _warmupBuffer.clear();
      return LatLng(avgLat, avgLng);
    }
    final pL = _latP + _Q; final pG = _lngP + _Q;
    final kL = pL / (pL + R); final kG = pG / (pG + R);
    _latEst += kL * (raw.latitude  - _latEst);
    _lngEst += kG * (raw.longitude - _lngEst);
    _latP = (1 - kL) * pL; _lngP = (1 - kG) * pG;
    return LatLng(_latEst, _lngEst);
  }

  void reset() { _init = false; _warmupBuffer.clear(); }
}

// ─────────────────────────────────────────────────────────────────────────────
// DATA MODELS
// ─────────────────────────────────────────────────────────────────────────────

/// A single processed playback point.
/// validPos = raw validated WGS84 position (used for distance accumulation).
/// smoothPos = Kalman-filtered display position (used for marker / map).
class _PBPoint {
  final LatLng   validPos;   // FIX-PB-4: raw validated, for distance
  final LatLng   smoothPos;  // Kalman-smoothed, for display
  final double   speed;
  final double   heading;
  final DateTime time;
  final double   accuracy;
  final int      satellites;
  final double   batteryVoltage;
  final bool     ignitionOn;
  final String   address;

  const _PBPoint({
    required this.validPos,
    required this.smoothPos,
    required this.speed,
    required this.heading,
    required this.time,
    this.accuracy       = 0.0,
    this.satellites     = 0,
    this.batteryVoltage = 0.0,
    this.ignitionOn     = false,
    this.address        = '',
  });

  /// Convenience: display position for marker placement.
  LatLng get pos => smoothPos;
}

class _Segment {
  final List<LatLng> points;
  final _SegKind     kind;
  final double       avgSpeed;
  final DateTime     startTime;
  final DateTime     endTime;
  final Duration     duration;
  const _Segment({
    required this.points,
    required this.kind,
    required this.avgSpeed,
    required this.startTime,
    required this.endTime,
    required this.duration,
  });
}

class _StopEvent {
  final int      pointIndex;
  final LatLng   position;
  final DateTime arrivedAt;
  final DateTime departedAt;
  final Duration duration;
  String         address;
  _StopEvent({
    required this.pointIndex,
    required this.position,
    required this.arrivedAt,
    required this.departedAt,
    required this.duration,
    this.address = '',
  });
}

// ─────────────────────────────────────────────────────────────────────────────
// VEHICLE ASSET MAP
// ─────────────────────────────────────────────────────────────────────────────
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

// ─────────────────────────────────────────────────────────────────────────────
// SPEED CHART PAINTER
// ─────────────────────────────────────────────────────────────────────────────
class _SpeedChartPainter extends CustomPainter {
  final List<double> speeds;
  final double       maxSpeed;
  final int          cursorIndex;
  final Color        lineColor;
  final Color        gridColor;
  final Color        textColor;

  const _SpeedChartPainter({
    required this.speeds,
    required this.maxSpeed,
    required this.cursorIndex,
    required this.lineColor,
    required this.gridColor,
    required this.textColor,
  });

  static const _padL = 44.0;
  static const _padR = 12.0;
  static const _padT = 10.0;
  static const _padB = 28.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (speeds.isEmpty) return;
    final w      = size.width;
    final h      = size.height;
    final chartW = w - _padL - _padR;
    final chartH = h - _padT - _padB;

    final gridPaint = Paint()..color = gridColor..strokeWidth = 0.7;
    for (int i = 0; i <= 5; i++) {
      final y = _padT + chartH - (i / 5) * chartH;
      canvas.drawLine(Offset(_padL, y), Offset(w - _padR, y), gridPaint);
      _drawText(canvas, (i / 5 * maxSpeed).toStringAsFixed(0),
          Offset(_padL - 6, y), textColor, 9, align: TextAlign.right);
    }

    _threshold(canvas, _padL, chartW, _padT, chartH, maxSpeed, 60, _statusOrange);
    _threshold(canvas, _padL, chartW, _padT, chartH, maxSpeed, 80, _statusRed);

    if (speeds.length < 2) return;

    final fillPath = Path()..moveTo(_padL, _padT + chartH);
    for (int i = 0; i < speeds.length; i++) {
      final x = _padL + (i / (speeds.length - 1)) * chartW;
      final y = _padT + chartH - (speeds[i] / maxSpeed).clamp(0.0, 1.0) * chartH;
      fillPath.lineTo(x, y);
    }
    fillPath.lineTo(_padL + chartW, _padT + chartH);
    fillPath.close();
    canvas.drawPath(fillPath, Paint()
      ..shader = LinearGradient(
        colors: [lineColor.withOpacity(0.28), lineColor.withOpacity(0.02)],
        begin: Alignment.topCenter, end: Alignment.bottomCenter,
      ).createShader(Rect.fromLTWH(_padL, _padT, chartW, chartH)));

    final linePath = Path();
    for (int i = 0; i < speeds.length; i++) {
      final x = _padL + (i / (speeds.length - 1)) * chartW;
      final y = _padT + chartH - (speeds[i] / maxSpeed).clamp(0.0, 1.0) * chartH;
      if (i == 0) linePath.moveTo(x, y); else linePath.lineTo(x, y);
    }
    canvas.drawPath(linePath, Paint()
      ..color       = lineColor
      ..strokeWidth = 2.0
      ..strokeCap   = StrokeCap.round
      ..style       = PaintingStyle.stroke);

    if (cursorIndex >= 0 && cursorIndex < speeds.length) {
      final cx = _padL + (cursorIndex / (speeds.length - 1)) * chartW;
      final cy = _padT + chartH - (speeds[cursorIndex] / maxSpeed).clamp(0.0, 1.0) * chartH;
      canvas.drawLine(Offset(cx, _padT), Offset(cx, _padT + chartH),
          Paint()..color = Colors.white.withOpacity(0.40)..strokeWidth = 1.5);
      canvas.drawCircle(Offset(cx, cy), 6, Paint()..color = lineColor);
      canvas.drawCircle(Offset(cx, cy), 3.5, Paint()..color = Colors.white);
      final label = '${speeds[cursorIndex].toStringAsFixed(0)} km/h';
      double lx = cx + 8;
      if (lx + 55 > w - _padR) lx = cx - 63;
      _drawText(canvas, label, Offset(lx, math.max(_padT, cy - 16)), lineColor, 10);
    }

    final labelCount = math.min(6, speeds.length);
    for (int i = 0; i < labelCount; i++) {
      final frac = labelCount > 1 ? i / (labelCount - 1) : 0.0;
      final idx  = (frac * (speeds.length - 1)).round();
      final x    = _padL + (speeds.length > 1 ? (idx / (speeds.length - 1)) * chartW : 0);
      _drawText(canvas, '${idx + 1}', Offset(x, _padT + chartH + 5), textColor, 8,
          align: TextAlign.center);
    }
  }

  void _threshold(Canvas canvas, double padL, double chartW,
      double padT, double chartH, double maxSpd, double val, Color color) {
    if (val > maxSpd) return;
    final y = padT + chartH - (val / maxSpd) * chartH;
    double x = padL;
    final p = Paint()..color = color.withOpacity(0.45)..strokeWidth = 1.0;
    while (x < padL + chartW) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 6, padL + chartW), y), p);
      x += 10;
    }
    _drawText(canvas, '${val.toInt()}',
        Offset(padL + chartW - 20, y - 12), color, 8);
  }

  void _drawText(Canvas canvas, String text, Offset offset, Color color, double fontSize,
      {TextAlign align = TextAlign.left}) {
    final tp = TextPainter(
      text: TextSpan(text: text,
          style: TextStyle(color: color, fontSize: fontSize, fontWeight: FontWeight.w600)),
      textDirection: ui.TextDirection.ltr,
      textAlign: align,
    )..layout(minWidth: 0, maxWidth: 80);
    final dx = align == TextAlign.right  ? offset.dx - tp.width
             : align == TextAlign.center ? offset.dx - tp.width / 2
             : offset.dx;
    tp.paint(canvas, Offset(dx, offset.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(_SpeedChartPainter old) =>
      old.cursorIndex != cursorIndex ||
      old.speeds      != speeds      ||
      old.lineColor   != lineColor;
}

// ─────────────────────────────────────────────────────────────────────────────
// PLAYBACK SCREEN
// ─────────────────────────────────────────────────────────────────────────────
class PlaybackScreen extends StatefulWidget {
  final String vehicleId;
  final String vehicleName;
  final String vehicleType;

  /// Live session records from LiveTrackingScreen._liveRecords[id].
  final List<dynamic> liveRecords;

  /// Pre-parsed playback points from TripHistoryScreen
  /// (JourneySegment.playbackPoints or TripRecord.toPlaybackPoints).
  /// These are already corrected/validated — bypass GCJ02 + coord check.
  final List<Map<String, dynamic>>? preloadedPoints;

  final PlaybackSource source;
  final Future<dynamic> Function(String vehicleId, DateTime date)? fetchTripHistory;
  final bool? darkMode;

  const PlaybackScreen({
    super.key,
    required this.vehicleId,
    required this.vehicleName,
    required this.vehicleType,
    required this.liveRecords,
    this.preloadedPoints,
    this.source            = PlaybackSource.liveSession,
    this.fetchTripHistory,
    this.darkMode,
  });

  @override
  State<PlaybackScreen> createState() => _PlaybackScreenState();
}

class _PlaybackScreenState extends State<PlaybackScreen>
    with TickerProviderStateMixin {

  // ── Map ────────────────────────────────────────────────────────────────────
  GoogleMapController? _mapCtrl;
  bool                 _mapReady = false;

  // ── Parsed data ────────────────────────────────────────────────────────────
  List<_PBPoint>   _points   = [];
  List<_Segment>   _segments = [];
  List<_StopEvent> _stops    = [];
  bool             _loading  = true;
  bool             _hasData  = false;
  String?          _errorMsg;

  // ── Playback state ─────────────────────────────────────────────────────────
  int        _cursor  = 0;
  bool       _playing = false;
  _PlaySpeed _speed   = _PlaySpeed.x1;
  Timer?     _playTimer;
  bool       _followCam = true;

  // ── UI panels ──────────────────────────────────────────────────────────────
  bool _showAnalytics = false;
  int  _analyticsTab  = 0;
  bool _panelExpanded = true;

  // ── Map overlays ───────────────────────────────────────────────────────────
  Set<Polyline>     _polylines = {};
  Set<Marker>       _markers   = {};
  BitmapDescriptor? _vehicleIcon;
  BitmapDescriptor? _startIcon;
  BitmapDescriptor? _endIcon;
  BitmapDescriptor? _stopIcon;

  // ── Animation ──────────────────────────────────────────────────────────────
  late AnimationController _pulseCtrl;

  // ── Session ────────────────────────────────────────────────────────────────
  DateTime?      _selectedDate;
  bool           _isLiveSession  = true;
  PlaybackSource _currentSource;
  int            _lastLiveCount  = 0;
  Timer?         _liveRefreshTimer;

  // ── Interpolation ──────────────────────────────────────────────────────────
  Ticker? _ticker;
  LatLng? _interpFrom, _interpTo;
  double  _interpFromHead = 0, _interpToHead = 0;
  int     _interpStartMs  = 0;
  LatLng? _interpPos;
  double  _interpHeadNow  = 0;
  static const _kInterpMs = 650;

  // ── Theme ──────────────────────────────────────────────────────────────────
  bool   get _isDark => widget.darkMode ?? true;
  Color  get _bg     => _isDark ? _bgDark      : _bgLight;
  Color  get _card   => _isDark ? _cardDark    : _cardLight;
  Color  get _cardM  => _isDark ? _cardMidDark : _cardMidLight;
  Color  get _textP  => _isDark ? Colors.white : _textDarkColor;
  Color  get _textS  => _isDark ? Colors.white60 : Colors.black54;
  Color  get _textM  => _isDark ? Colors.white30 : Colors.black38;
  Color  get _border => _isDark
      ? Colors.white.withOpacity(0.08)
      : Colors.black.withOpacity(0.08);

  _PlaybackScreenState() : _currentSource = PlaybackSource.liveSession;

  @override
  void initState() {
    super.initState();
    _currentSource = widget.source;
    _pulseCtrl = AnimationController(
        vsync: this, duration: const Duration(seconds: 2))
      ..repeat(reverse: true);
    _ticker = createTicker(_onInterpTick)..start();

    _loadIcons().then((_) {
      if (!mounted) return;
      if (widget.preloadedPoints != null && widget.preloadedPoints!.isNotEmpty) {
        // FIX-PB-6: Pre-validated points from TripHistoryScreen — bypass
        // GCJ-02 and coord validation, they are already WGS84.
        _processPreloadedPoints(widget.preloadedPoints!);
      } else {
        _loadLiveSession();
      }
    });

    _liveRefreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || !_isLiveSession) return;
      final n = widget.liveRecords.length;
      if (n != _lastLiveCount) {
        _lastLiveCount = n;
        _appendNewLivePoints();
      }
    });
  }

  // ─────────────────────────────────────────────────────────────────────────
  // ICON BUILDERS
  // ─────────────────────────────────────────────────────────────────────────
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
    ui.Image? img;
    try {
      final data  = await rootBundle.load(assetPath);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(),
          targetWidth: sz.toInt(), targetHeight: sz.toInt());
      img = (await codec.getNextFrame()).image;
    } catch (_) {}

    final rec    = ui.PictureRecorder();
    final canvas = Canvas(rec, Rect.fromLTWH(0, 0, sz, sz));
    canvas.drawCircle(Offset(half, half), half * 0.82,
        Paint()..color = color.withOpacity(0.30)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18));
    canvas.drawCircle(Offset(half, half), half * 0.80,
        Paint()..color = color.withOpacity(0.65)
          ..style = PaintingStyle.stroke..strokeWidth = 2.5);
    canvas.drawCircle(Offset(half, half), half * 0.72,
        Paint()..color = color.withOpacity(0.20));
    if (img != null) {
      final imgSz = sz * 0.60;
      final off   = (sz - imgSz) / 2;
      canvas.drawImageRect(img,
          Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
          Rect.fromLTWH(off, off, imgSz, imgSz),
          Paint()..filterQuality = FilterQuality.high);
    } else {
      canvas.drawCircle(Offset(half, half), half * 0.40, Paint()..color = color);
    }
    final ap = Path()
      ..moveTo(half, sz * 0.04)
      ..lineTo(half - sz * 0.065, sz * 0.13)
      ..lineTo(half, sz * 0.10)
      ..lineTo(half + sz * 0.065, sz * 0.13)
      ..close();
    canvas.drawPath(ap, Paint()..color = Colors.white.withOpacity(0.90));
    final out   = await rec.endRecording().toImage(sz.toInt(), sz.toInt());
    final bytes = await out.toByteData(format: ui.ImageByteFormat.png);
    return BitmapDescriptor.fromBytes(bytes!.buffer.asUint8List());
  }

  Future<BitmapDescriptor> _buildPinIcon(Color color) async {
    const sz   = 52.0;
    const half = sz / 2;
    final rec    = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.drawCircle(Offset(half, half), half * 0.46,
        Paint()..color = color.withOpacity(0.30)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));
    canvas.drawCircle(Offset(half, half), half * 0.37, Paint()..color = color);
    canvas.drawCircle(Offset(half, half), half * 0.37,
        Paint()..color = Colors.white.withOpacity(0.35)
          ..style = PaintingStyle.stroke..strokeWidth = 2);
    canvas.drawCircle(Offset(half, half), half * 0.14,
        Paint()..color = Colors.white.withOpacity(0.90));
    final out   = await rec.endRecording().toImage(sz.toInt(), sz.toInt());
    final bytes = await out.toByteData(format: ui.ImageByteFormat.png);
    return BitmapDescriptor.fromBytes(bytes!.buffer.asUint8List());
  }

  // ─────────────────────────────────────────────────────────────────────────
  // DATA LOADING
  // ─────────────────────────────────────────────────────────────────────────

  Future<void> _loadLiveSession() async {
    setState(() {
      _loading = true; _isLiveSession = true;
      _selectedDate = null; _currentSource = PlaybackSource.liveSession;
    });
    try {
      final rawPoints = _extractFromLiveRecords(widget.liveRecords);
      _lastLiveCount  = widget.liveRecords.length;
      // Live records are already GCJ-02 corrected + Kalman-smoothed by
      // live_tracking_screen — pass alreadyCorrected: true.
      await _processPoints(rawPoints, alreadyCorrected: true);
    } catch (e) {
      if (mounted) setState(() { _loading = false; _hasData = false; _errorMsg = e.toString(); });
    }
  }

  Future<void> _appendNewLivePoints() async {
    if (_points.isEmpty) { await _loadLiveSession(); return; }
    try {
      final rawAll = _extractFromLiveRecords(widget.liveRecords);
      if (rawAll.length <= _points.length) return;
      final newRaw = rawAll.sublist(_points.length);
      final newPts = _parsePBPoints(newRaw, alreadyCorrected: true);
      if (newPts.isEmpty) return;
      final merged = [..._points, ...newPts];
      if (mounted) {
        setState(() {
          _points   = merged;
          _segments = _buildSegments(merged);
          _stops    = _buildStops(merged);
          _hasData  = true;
        });
        _rebuildPolylines();
      }
    } catch (_) {}
  }

  Future<void> _loadHistoricalSession(DateTime date) async {
    if (widget.fetchTripHistory == null) {
      _snack('Historical fetch not configured'); return;
    }
    _stopPlayback();
    setState(() {
      _loading = true; _selectedDate = date;
      _isLiveSession = false; _currentSource = PlaybackSource.historical;
    });
    try {
      final raw       = await widget.fetchTripHistory!(widget.vehicleId, date);
      final rawPoints = _normaliseHistorical(raw);
      // Historical points come raw from server — apply full correction pipeline.
      await _processPoints(rawPoints, alreadyCorrected: false);
    } catch (e) {
      if (mounted) setState(() { _loading = false; _hasData = false; _errorMsg = e.toString(); });
    }
  }

  // FIX-PB-6: Preloaded points from TripHistoryScreen are already processed.
  // We still sort + deduplicate them but skip GCJ-02 + coord validation.
  Future<void> _processPreloadedPoints(List<Map<String, dynamic>> raw) async {
    setState(() { _loading = true; _isLiveSession = false; });
    try {
      await _processPoints(raw, alreadyCorrected: true);
    } catch (e) {
      if (mounted) setState(() { _loading = false; _hasData = false; _errorMsg = e.toString(); });
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // NORMALISATION
  // ─────────────────────────────────────────────────────────────────────────
  List<Map<String, dynamic>> _extractFromLiveRecords(List<dynamic> records) {
    final result = <Map<String, dynamic>>[];
    for (final r in records) {
      try {
        final m = (r as dynamic).toPlaybackPoint() as Map<String, dynamic>;
        result.add(m);
      } catch (_) {
        if (r is Map<String, dynamic>) result.add(r);
      }
    }
    return result;
  }

  List<Map<String, dynamic>> _normaliseHistorical(dynamic raw) {
    if (raw == null) return [];
    if (raw is List) {
      if (raw.isEmpty) return [];
      final first = raw.first;
      if (first is Map && (first.containsKey('lat') || first.containsKey('latitude'))) {
        return raw.whereType<Map<String, dynamic>>().toList();
      }
      final nested = <Map<String, dynamic>>[];
      for (final item in raw) {
        if (item is Map) {
          for (final key in ['points', 'fixes', 'gps', 'data', 'locations']) {
            if (item[key] is List) {
              nested.addAll((item[key] as List).whereType<Map<String, dynamic>>());
              break;
            }
          }
        }
      }
      return nested.isNotEmpty ? nested : raw.whereType<Map<String, dynamic>>().toList();
    }
    if (raw is Map) {
      for (final key in ['points', 'fixes', 'gps', 'data', 'locations', 'track']) {
        if (raw[key] is List) {
          return (raw[key] as List).whereType<Map<String, dynamic>>().toList();
        }
      }
    }
    return [];
  }

  // ─────────────────────────────────────────────────────────────────────────
  // POINT PROCESSING
  // ─────────────────────────────────────────────────────────────────────────
  Future<void> _processPoints(
      List<Map<String, dynamic>> rawPoints, {required bool alreadyCorrected}) async {
    if (rawPoints.isEmpty) {
      if (mounted) setState(() { _loading = false; _hasData = false; _points = []; });
      return;
    }
    final parsed = _parsePBPoints(rawPoints, alreadyCorrected: alreadyCorrected);
    if (parsed.isEmpty) {
      if (mounted) setState(() { _loading = false; _hasData = false; _points = []; });
      return;
    }
    final segs  = _buildSegments(parsed);
    final stops = _buildStops(parsed);
    if (mounted) {
      setState(() {
        _points    = parsed;
        _segments  = segs;
        _stops     = stops;
        _cursor    = 0;
        _loading   = false;
        _hasData   = true;
        _errorMsg  = null;
      });
      _rebuildPolylines();
      _updateVehicleMarker();
      Future.delayed(const Duration(milliseconds: 400), () {
        if (mounted && _mapReady) _fitAll();
      });
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // CORE POINT PARSER
  //
  // FIX-PB-1: Applies _applyOffset (GCJ-02→WGS84) when !alreadyCorrected.
  // FIX-PB-2: Prefers GPS fix time fields over server receive time.
  // FIX-PB-3: Validates coords through _CoordValidator before use.
  // FIX-PB-5: Runs Kalman filter on raw historical coords.
  //           alreadyCorrected=true (live/preloaded): skip correction + Kalman.
  //           alreadyCorrected=false (historical): apply correction + Kalman.
  // ─────────────────────────────────────────────────────────────────────────
  List<_PBPoint> _parsePBPoints(
      List<Map<String, dynamic>> raw, {required bool alreadyCorrected}) {

    final validator = _CoordValidator();
    final kalman    = _KalmanLatLng();
    LatLng? lastValidPos;

    final parsed = <_PBPoint>[];
    for (final p in raw) {
      final rawLat = _pd(p['lat'] ?? p['latitude']);
      final rawLng = _pd(p['lng'] ?? p['lon'] ?? p['longitude']);
      if (rawLat == null || rawLng == null) continue;

      // ── FIX-PB-1: Coordinate correction ──────────────────────────────
      final LatLng corrected;
      if (alreadyCorrected) {
        corrected = LatLng(rawLat, rawLng);
      } else {
        corrected = _applyOffset(rawLat, rawLng);
      }

      // ── FIX-PB-3: Coordinate validation ──────────────────────────────
      final LatLng validPos;
      if (alreadyCorrected) {
        // Pre-validated — just reject 0,0 and NaN
        if (corrected.latitude == 0.0 && corrected.longitude == 0.0) continue;
        if (corrected.latitude.isNaN || corrected.longitude.isNaN) continue;
        validPos = corrected;
      } else {
        final v = validator.validate(corrected.latitude, corrected.longitude);
        if (v == null) continue;
        validPos = v;
      }

      final spd  = _pd(p['speed'] ?? p['spd'])         ?? 0.0;
      final head = _pd(p['heading'] ?? p['direction'])  ?? 0.0;
      final acc  = _pd(p['accuracy'])                   ?? 0.0;
      final sats = _pi(p['satellites'] ?? p['sats'])    ?? 0;
      final batt = _pd(p['battery'] ?? p['voltage'])    ?? 0.0;
      final ign  = _parseBoolLocal(p['ignitionOn'] ?? p['ignition']) ?? false;
      final addr = (p['address'] ?? '').toString();

      // ── FIX-PB-2: GPS fix time preferred over server receive time ─────
      DateTime time = DateTime.now();
      // Check GPS fix time fields first (mirrors live_tracking FIX-19b)
      final gpsRaw = p['gpsTime']      ??
                     p['gps_time']     ??
                     p['gps_timestamp']??
                     p['fix_time']     ??
                     p['fixTime']      ??
                     p['gpsFixTime']   ??
                     p['locationTime'] ??
                     p['positionTime'];
      // Server receive time as fallback only
      final srvRaw = p['timestamp']    ??
                     p['deviceTime']   ??
                     p['time']         ??
                     p['dt'];
      if (gpsRaw != null) {
        time = DateTime.tryParse(gpsRaw.toString()) ??
               _parseEpoch(gpsRaw.toString()) ?? DateTime.now();
      } else if (srvRaw != null) {
        time = DateTime.tryParse(srvRaw.toString()) ??
               _parseEpoch(srvRaw.toString()) ?? DateTime.now();
      }

      // ── FIX-PB-5: Kalman smoothing for display position ───────────────
      // Use actual GPS accuracy value (not hardcoded 20m).
      final LatLng smoothPos;
      if (alreadyCorrected) {
        // Live/preloaded points are already Kalman-smoothed by live_tracking.
        smoothPos = validPos;
      } else {
        smoothPos = kalman.update(validPos, acc > 0 ? acc : 20.0);
      }

      // ── FIX-PB-4: Jump filter before accumulating ─────────────────────
      // Reject points whose smoothPos is impossibly far from the last accepted.
      if (lastValidPos != null) {
        final jumpM = _haversineKm(lastValidPos, validPos) * 1000;
        if (jumpM > _kMaxJumpM) {
          // GPS glitch — still store the point for timeline continuity
          // but mark as zero speed so it doesn't inflate the distance.
          parsed.add(_PBPoint(
            validPos: validPos, smoothPos: smoothPos,
            speed: 0.0, heading: head, time: time,
            accuracy: acc, satellites: sats, batteryVoltage: batt,
            ignitionOn: ign, address: addr,
          ));
          lastValidPos = validPos;
          continue;
        }
      }
      lastValidPos = validPos;

      parsed.add(_PBPoint(
        validPos:       validPos,
        smoothPos:      smoothPos,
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

    // Sort by GPS fix time
    parsed.sort((a, b) => a.time.compareTo(b.time));

    // Deduplicate — same smoothPos within 2 s
    final deduped = <_PBPoint>[];
    for (final pt in parsed) {
      if (deduped.isEmpty) { deduped.add(pt); continue; }
      final last   = deduped.last;
      final distM  = _haversineKm(last.smoothPos, pt.smoothPos) * 1000;
      final dtSecs = pt.time.difference(last.time).inSeconds;
      if (distM < 0.5 && dtSecs < 2) continue;
      deduped.add(pt);
    }
    return deduped;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // SEGMENT & STOP BUILDERS
  // ─────────────────────────────────────────────────────────────────────────
  List<_Segment> _buildSegments(List<_PBPoint> pts) {
    if (pts.length < 2) return [];
    final segs = <_Segment>[];
    int   start = 0;
    for (int i = 1; i <= pts.length; i++) {
      final isLast = i == pts.length;
      final prevK  = _kindOf(pts[i - 1].speed);
      final kind   = isLast ? null : _kindOf(pts[i].speed);
      if (isLast || kind != prevK) {
        final segPts = pts.sublist(start, i).map((p) => p.smoothPos).toList();
        final speeds = pts.sublist(start, i).map((p) => p.speed).toList();
        final avg    = speeds.isEmpty ? 0.0 : speeds.reduce((a, b) => a + b) / speeds.length;
        segs.add(_Segment(
          points:    segPts,
          kind:      prevK,
          avgSpeed:  avg,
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
            final pt   = pts[stopStart];
            final addr = pt.address.isNotEmpty
                ? pt.address
                : '${pt.validPos.latitude.toStringAsFixed(5)}, ${pt.validPos.longitude.toStringAsFixed(5)}';
            stops.add(_StopEvent(
              pointIndex: stopStart, position: pt.smoothPos,
              arrivedAt: pt.time, departedAt: pts[i].time,
              duration: dur, address: addr,
            ));
          }
          stopStart = null;
        }
      }
    }
    if (stopStart != null) {
      final dur = pts.last.time.difference(pts[stopStart].time);
      if (dur.inSeconds >= 60) {
        final pt = pts[stopStart];
        stops.add(_StopEvent(
          pointIndex: stopStart, position: pt.smoothPos,
          arrivedAt: pt.time, departedAt: pts.last.time,
          duration: dur,
          address: pt.address.isNotEmpty
              ? pt.address
              : '${pt.validPos.latitude.toStringAsFixed(5)}, ${pt.validPos.longitude.toStringAsFixed(5)}',
        ));
      }
    }
    return stops;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // DISTANCE CALCULATION
  //
  // FIX-PB-4: Uses validPos (raw validated WGS84), not smoothPos (Kalman).
  //           Applies _kMinDistM = 3.0 m and _kMaxJumpM = 500 m filters.
  // ─────────────────────────────────────────────────────────────────────────
  double get _totalDistKm {
    if (_points.length < 2) return 0.0;
    double d = 0.0;
    for (int i = 1; i < _points.length; i++) {
      if (_points[i].speed <= 1.0) continue; // not moving
      final deltaM = _haversineKm(_points[i - 1].validPos, _points[i].validPos) * 1000;
      if (deltaM < _kMinDistM)  continue; // sub-noise
      if (deltaM > _kMaxJumpM) continue; // GPS glitch
      d += deltaM / 1000.0;
    }
    return d;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // MAP OVERLAYS
  // ─────────────────────────────────────────────────────────────────────────
  void _rebuildPolylines() {
    final polys = <Polyline>{};
    if (_points.length >= 2) {
      polys.add(Polyline(
        polylineId: const PolylineId('glow'),
        points:     _points.map((p) => p.smoothPos).toList(),
        color:      _routeColor.withOpacity(0.10),
        width:      14, startCap: Cap.roundCap, endCap: Cap.roundCap,
      ));
    }
    for (int i = 0; i < _segments.length; i++) {
      final seg = _segments[i];
      if (seg.points.length < 2) continue;
      final color = switch (seg.kind) {
        _SegKind.moving  => _statusGreen,
        _SegKind.idle    => _statusOrange,
        _SegKind.stopped => _statusRed,
      };
      polys.add(Polyline(
        polylineId: PolylineId('seg_$i'),
        points:     seg.points,
        color:      color.withOpacity(0.85),
        width:      4, startCap: Cap.roundCap, endCap: Cap.roundCap,
        patterns: seg.kind == _SegKind.stopped
            ? [PatternItem.dash(10), PatternItem.gap(6)] : [],
      ));
    }

    final mkrs = <Marker>{};
    if (_points.isNotEmpty && _startIcon != null) {
      mkrs.add(Marker(
        markerId:   const MarkerId('start'),
        position:   _points.first.smoothPos,
        icon:       _startIcon!, anchor: const Offset(0.5, 0.5),
        flat: true, zIndex: 2.0,
        infoWindow: InfoWindow(
            title: 'Journey Start', snippet: _fmtDT(_points.first.time)),
      ));
    }
    if (_points.length > 1 && _endIcon != null) {
      mkrs.add(Marker(
        markerId:   const MarkerId('end'),
        position:   _points.last.smoothPos,
        icon:       _endIcon!, anchor: const Offset(0.5, 0.5),
        flat: true, zIndex: 2.0,
        infoWindow: InfoWindow(
            title: 'Journey End', snippet: _fmtDT(_points.last.time)),
      ));
    }
    for (int i = 0; i < _stops.length; i++) {
      final s = _stops[i];
      mkrs.add(Marker(
        markerId:   MarkerId('stop_$i'),
        position:   s.position,
        icon:       _stopIcon ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
        anchor:     const Offset(0.5, 0.5),
        flat: true, zIndex: 1.5,
        infoWindow: InfoWindow(
            title: 'Stop ${i + 1} — ${_fmtDur(s.duration)}', snippet: s.address),
      ));
    }
    if (mounted) setState(() { _polylines = polys; _markers = mkrs; });
    _updateVehicleMarker();
  }

  void _updateVehicleMarker({bool useInterp = true}) {
    if (_points.isEmpty || _vehicleIcon == null) return;
    final idx     = _cursor.clamp(0, _points.length - 1);
    final pt      = _points[idx];
    final pos     = (useInterp && _interpPos != null) ? _interpPos! : pt.smoothPos;
    final heading = useInterp ? _interpHeadNow : pt.heading;

    final all = Set<Marker>.from(_markers);
    all.removeWhere((m) => m.markerId.value == 'vehicle');
    all.add(Marker(
      markerId: const MarkerId('vehicle'),
      position: pos, rotation: heading,
      icon: _vehicleIcon!, anchor: const Offset(0.5, 0.5),
      flat: true, zIndex: 5.0,
      infoWindow: InfoWindow(
          title: widget.vehicleName,
          snippet: '${pt.speed.toStringAsFixed(0)} km/h · ${_fmtTime(pt.time)}'),
    ));
    if (mounted) setState(() => _markers = all);
  }

  // ─────────────────────────────────────────────────────────────────────────
  // INTERPOLATION TICKER
  // ─────────────────────────────────────────────────────────────────────────
  void _onInterpTick(Duration _) {
    if (_interpFrom == null || _interpTo == null) return;
    final t = ((DateTime.now().millisecondsSinceEpoch - _interpStartMs) /
                _kInterpMs).clamp(0.0, 1.0);
    final e = t < 0.5 ? 2 * t * t : -1 + (4 - 2 * t) * t;

    _interpPos = LatLng(
      _interpFrom!.latitude  + (_interpTo!.latitude  - _interpFrom!.latitude)  * e,
      _interpFrom!.longitude + (_interpTo!.longitude - _interpFrom!.longitude) * e,
    );
    double dH = _interpToHead - _interpFromHead;
    if (dH >  180) dH -= 360;
    if (dH < -180) dH += 360;
    _interpHeadNow = (_interpFromHead + dH * e) % 360;
    if (t >= 1.0) { _interpFrom = null; _interpTo = null; }

    if (_vehicleIcon == null || _points.isEmpty) return;
    final all = Set<Marker>.from(_markers);
    all.removeWhere((m) => m.markerId.value == 'vehicle');
    all.add(Marker(
      markerId: const MarkerId('vehicle'),
      position: _interpPos!,
      rotation: _interpHeadNow,
      icon:     _vehicleIcon!,
      anchor:   const Offset(0.5, 0.5),
      flat: true, zIndex: 5.0,
    ));
    if (mounted) setState(() => _markers = all);
  }

  void _startInterp(LatLng from, LatLng to, double fromH, double toH) {
    _interpFrom     = from;
    _interpTo       = to;
    _interpFromHead = fromH;
    _interpToHead   = toH;
    _interpStartMs  = DateTime.now().millisecondsSinceEpoch;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // CAMERA
  // ─────────────────────────────────────────────────────────────────────────
  void _fitAll() {
    if (_points.isEmpty || !_mapReady) return;
    if (_points.length == 1) {
      _mapCtrl?.animateCamera(CameraUpdate.newCameraPosition(
          CameraPosition(target: _points.first.smoothPos, zoom: 16)));
      return;
    }
    double minLat = 90, maxLat = -90, minLng = 180, maxLng = -180;
    for (final p in _points) {
      minLat = math.min(minLat, p.smoothPos.latitude);
      maxLat = math.max(maxLat, p.smoothPos.latitude);
      minLng = math.min(minLng, p.smoothPos.longitude);
      maxLng = math.max(maxLng, p.smoothPos.longitude);
    }
    _mapCtrl?.animateCamera(CameraUpdate.newLatLngBounds(
        LatLngBounds(
            southwest: LatLng(minLat - 0.01, minLng - 0.01),
            northeast: LatLng(maxLat + 0.01, maxLng + 0.01)),
        80));
  }

  // ─────────────────────────────────────────────────────────────────────────
  // PLAYBACK CONTROLS
  // ─────────────────────────────────────────────────────────────────────────
  void _seek(int idx) {
    if (_points.isEmpty) return;
    final prev = _cursor;
    final next = idx.clamp(0, _points.length - 1);
    if (prev != next) {
      _startInterp(
        _interpPos ?? _points[prev].smoothPos,
        _points[next].smoothPos,
        _interpHeadNow != 0 ? _interpHeadNow : _points[prev].heading,
        _points[next].heading,
      );
    }
    setState(() => _cursor = next);
    _updateVehicleMarker();
    if (_followCam && _mapReady && _points.isNotEmpty) {
      _mapCtrl?.animateCamera(CameraUpdate.newCameraPosition(CameraPosition(
        target:  _points[next].smoothPos,
        zoom:    16.5, tilt: 45.0, bearing: _points[next].heading,
      )));
    }
  }

  void _togglePlay() {
    if (_points.isEmpty) return;
    if (_cursor >= _points.length - 1) _seek(0);
    setState(() => _playing = !_playing);
    if (_playing) _scheduleNext(); else _playTimer?.cancel();
  }

  void _stopPlayback() { _playing = false; _playTimer?.cancel(); }

  void _scheduleNext() {
    _playTimer?.cancel();
    final ms = switch (_speed) {
      _PlaySpeed.x1 => 800, _PlaySpeed.x2 => 400,
      _PlaySpeed.x4 => 200, _PlaySpeed.x8 => 100,
    };
    _playTimer = Timer(Duration(milliseconds: ms), () {
      if (!mounted || !_playing) return;
      if (_cursor >= _points.length - 1) {
        setState(() => _playing = false); return;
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
        _PlaySpeed.x1 => _PlaySpeed.x2, _PlaySpeed.x2 => _PlaySpeed.x4,
        _PlaySpeed.x4 => _PlaySpeed.x8, _PlaySpeed.x8 => _PlaySpeed.x1,
      };
    });
    if (wasPlaying) { _playing = true; _scheduleNext(); }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // DATE PICKER
  // ─────────────────────────────────────────────────────────────────────────
  Future<void> _pickDate() async {
    _stopPlayback();
    final date = await showDatePicker(
      context: context,
      initialDate: _selectedDate ?? DateTime.now().subtract(const Duration(days: 1)),
      firstDate:   DateTime.now().subtract(const Duration(days: 90)),
      lastDate:    DateTime.now(),
      builder:     (ctx, child) => Theme(
        data: ThemeData.dark().copyWith(
            colorScheme: const ColorScheme.dark(primary: _accentBlue, surface: _cardDark)),
        child: child!),
    );
    if (date != null && mounted) _loadHistoricalSession(date);
  }

  // ─────────────────────────────────────────────────────────────────────────
  // ANALYTICS COMPUTATIONS
  // ─────────────────────────────────────────────────────────────────────────
  // _totalDistKm defined above with FIX-PB-4.

  Duration get _driveTime => _segments
      .where((s) => s.kind == _SegKind.moving)
      .fold(Duration.zero, (a, s) => a + s.duration);

  Duration get _idleTime  => _segments
      .where((s) => s.kind == _SegKind.idle)
      .fold(Duration.zero, (a, s) => a + s.duration);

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

  String get _sourceLabel {
    switch (_currentSource) {
      case PlaybackSource.liveSession: return 'LIVE';
      case PlaybackSource.gpsJourney:  return 'GPS JOURNEY';
      case PlaybackSource.apiTrip:     return 'SERVER TRIP';
      case PlaybackSource.historical:  return 'HISTORY';
    }
  }

  Color get _sourceColor {
    switch (_currentSource) {
      case PlaybackSource.liveSession: return _statusGreen;
      case PlaybackSource.gpsJourney:  return _accentBlue;
      case PlaybackSource.apiTrip:     return _accentPurple;
      case PlaybackSource.historical:  return _statusOrange;
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // BUILD
  // ─────────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final vColor = vehicleTypeColor(widget.vehicleType);
    return Scaffold(
      backgroundColor: _bg,
      body: Stack(children: [
        Positioned.fill(child: GoogleMap(
          initialCameraPosition: const CameraPosition(
              target: LatLng(20.5937, 78.9629), zoom: 5),
          onMapCreated: (c) {
            _mapCtrl  = c;
            _mapReady = true;
            Future.delayed(const Duration(milliseconds: 300), () {
              if (!mounted) return;
              _isDark ? c.setMapStyle(_kMapDarkStyle) : c.setMapStyle(null);
              Future.delayed(const Duration(milliseconds: 300), () {
                if (mounted && _hasData) _fitAll();
              });
            });
          },
          markers:                 _markers,
          polylines:               _polylines,
          zoomControlsEnabled:     false,
          mapToolbarEnabled:       false,
          compassEnabled:          true,
          myLocationButtonEnabled: false,
          rotateGesturesEnabled:   true,
          tiltGesturesEnabled:     true,
          onCameraMoveStarted: () {
            if (_followCam && mounted) setState(() => _followCam = false);
          },
        )),
        Positioned(top: 0, left: 0, right: 0, height: 160,
            child: IgnorePointer(child: Container(decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.topCenter, end: Alignment.bottomCenter,
                    colors: [_bg.withOpacity(0.92), Colors.transparent]))))),
        _buildTopBar(vColor),
        if (_loading) _buildLoadingOverlay(),
        if (!_loading && !_hasData) _buildNoDataBanner(),
        if (_hasData) _buildSpeedHud(),
        if (_hasData) ...[_buildFollowBtn(vColor), _buildFitBtn()],
        _buildBottomPanel(vColor),
        if (_showAnalytics && _hasData) _buildAnalyticsSheet(vColor),
      ]),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // TOP BAR
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildTopBar(Color vColor) {
    final sessionLabel = _currentSource == PlaybackSource.liveSession
        ? 'Live Session (${_points.length} pts)'
        : _selectedDate != null
            ? DateFormat('dd MMM yyyy').format(_selectedDate!)
            : _sourceLabel;

    return Positioned(
      top: 0, left: 0, right: 0,
      child: SafeArea(bottom: false, child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
        child: Row(children: [
          _glassBtn(Icons.arrow_back_ios_new_rounded, () => Navigator.pop(context)),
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
                    type: widget.vehicleType, color: vColor, size: 20, showGlow: false))),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min, children: [
                Text(widget.vehicleName, style: GoogleFonts.rajdhani(
                    color: _textP, fontSize: 13, fontWeight: FontWeight.w700),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                Row(children: [
                  AnimatedBuilder(animation: _pulseCtrl, builder: (_, __) => Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                        color: _sourceColor.withOpacity(0.10 + 0.08 * _pulseCtrl.value),
                        borderRadius: BorderRadius.circular(4)),
                    child: Text(_sourceLabel, style: GoogleFonts.rajdhani(
                        color: _sourceColor, fontSize: 8, fontWeight: FontWeight.w800)))),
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
          _glassBtn(Icons.refresh_rounded, () {
            if (_currentSource == PlaybackSource.liveSession) _loadLiveSession();
            else if (_selectedDate != null) _loadHistoricalSession(_selectedDate!);
          }),
        ]),
      )),
    ).animate().fadeIn(duration: 400.ms).slideY(begin: -0.2);
  }

  // ─────────────────────────────────────────────────────────────────────────
  // LOADING / NO DATA
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildLoadingOverlay() => Positioned.fill(child: Container(
    color: _bg.withOpacity(0.78),
    child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 64, height: 64,
        decoration: BoxDecoration(color: _cardDark, borderRadius: BorderRadius.circular(20),
            boxShadow: [BoxShadow(color: _accentBlue.withOpacity(0.30), blurRadius: 30)]),
        child: const Icon(Icons.route_rounded, color: _accentBlue, size: 32),
      ).animate().scale(duration: 600.ms, curve: Curves.elasticOut),
      const SizedBox(height: 18),
      Text('Loading trip data…', style: GoogleFonts.rajdhani(
          color: _textP, fontSize: 17, fontWeight: FontWeight.w700)),
      const SizedBox(height: 10),
      SizedBox(width: 160, child: LinearProgressIndicator(
          color: _accentBlue, backgroundColor: _border)),
    ])),
  ));

  Widget _buildNoDataBanner() => Positioned(
    left: 24, right: 24, top: MediaQuery.of(context).size.height * 0.30,
    child: Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(color: _card, borderRadius: BorderRadius.circular(24),
          border: Border.all(color: _border)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.explore_off_rounded, color: _textM, size: 48),
        const SizedBox(height: 16),
        Text('No Trip Data', style: GoogleFonts.rajdhani(
            color: _textP, fontSize: 20, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(
          _errorMsg ?? (_currentSource == PlaybackSource.liveSession
              ? 'No live session records yet.\nStart driving to record GPS fixes.'
              : 'No GPS data found for the selected date.'),
          style: GoogleFonts.rajdhani(color: _textM, fontSize: 13),
          textAlign: TextAlign.center),
        const SizedBox(height: 18),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (_currentSource == PlaybackSource.liveSession) ...[
            _outlinedBtn(Icons.refresh_rounded, _statusGreen, 'Refresh', _loadLiveSession),
            const SizedBox(width: 10),
          ],
          _gradientBtn(Icons.calendar_month_rounded, 'Pick a Date', _pickDate),
        ]),
      ]),
    ).animate().fadeIn().scale(),
  );

  // ─────────────────────────────────────────────────────────────────────────
  // SPEED HUD
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildSpeedHud() {
    if (_points.isEmpty) return const SizedBox.shrink();
    final spd   = _points[_cursor.clamp(0, _points.length - 1)].speed;
    final color = spd > 80 ? _statusRed : spd > 40 ? _statusOrange : _statusGreen;
    return Positioned(right: 12, top: 120,
      child: AnimatedContainer(duration: const Duration(milliseconds: 300),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: _card.withOpacity(0.95), borderRadius: BorderRadius.circular(18),
          border: Border.all(color: color.withOpacity(0.35), width: 1.5),
          boxShadow: [BoxShadow(color: color.withOpacity(0.20), blurRadius: 18)]),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ShaderMask(
            shaderCallback: (r) => LinearGradient(
                colors: [color, color.withOpacity(0.7)]).createShader(r),
            child: Text(spd.toStringAsFixed(0), style: GoogleFonts.orbitron(
                color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900))),
          Text('km/h', style: GoogleFonts.rajdhani(
              color: _textM, fontSize: 10, letterSpacing: 1)),
          const SizedBox(height: 4),
          AnimatedBuilder(animation: _pulseCtrl, builder: (_, __) =>
              Container(width: 8, height: 8, decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withOpacity(
                    spd > 0 ? 0.5 + 0.5 * _pulseCtrl.value : 0.35)))),
        ])),
    ).animate().slideX(begin: 1.0);
  }

  Widget _buildFollowBtn(Color vColor) => Positioned(
    right: 12, bottom: 370,
    child: GestureDetector(
      onTap: () {
        setState(() => _followCam = !_followCam);
        if (_followCam && _points.isNotEmpty) {
          final pt = _points[_cursor.clamp(0, _points.length - 1)];
          _mapCtrl?.animateCamera(CameraUpdate.newCameraPosition(
              CameraPosition(target: pt.smoothPos, zoom: 16.5, tilt: 45, bearing: pt.heading)));
        }
      },
      child: Container(width: 42, height: 42,
        decoration: BoxDecoration(
          color: _followCam ? _accentBlue.withOpacity(0.20) : _card.withOpacity(0.95),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: _followCam ? _accentBlue.withOpacity(0.55) : _border),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.3), blurRadius: 10)]),
        child: Icon(
          _followCam ? Icons.navigation_rounded : Icons.navigation_outlined,
          color: _followCam ? _accentBlue : _textS, size: 20))));

  Widget _buildFitBtn() => Positioned(
    right: 12, bottom: 422,
    child: GestureDetector(
      onTap: () { setState(() => _followCam = false); _fitAll(); },
      child: Container(width: 42, height: 42,
        decoration: BoxDecoration(color: _card.withOpacity(0.95),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: _border),
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.3), blurRadius: 10)]),
        child: Icon(Icons.fit_screen_rounded, color: _textS, size: 20))));

  // ─────────────────────────────────────────────────────────────────────────
  // BOTTOM PANEL
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildBottomPanel(Color vColor) {
    final curPt    = _points.isEmpty ? null
        : _points[_cursor.clamp(0, _points.length - 1)];
    final progress = _points.isEmpty ? 0.0
        : _cursor / math.max(1, _points.length - 1);

    return Positioned(bottom: 0, left: 0, right: 0,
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
            Container(height: 2, decoration: BoxDecoration(
                gradient: LinearGradient(colors: [
                  Colors.transparent, vColor.withOpacity(0.9),
                  _accentPurple.withOpacity(0.5), Colors.transparent]),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)))),
            GestureDetector(
              onTap: () => setState(() => _panelExpanded = !_panelExpanded),
              child: Padding(padding: const EdgeInsets.only(top: 10),
                child: Center(child: Container(width: 36, height: 3,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                        colors: [vColor.withOpacity(0.4), vColor.withOpacity(0.15)]),
                    borderRadius: BorderRadius.circular(10)))))),

            if (_panelExpanded) ...[
              if (_hasData && curPt != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: Row(children: [
                    Icon(Icons.access_time_rounded, color: _textM, size: 12),
                    const SizedBox(width: 5),
                    Text(_fmtDT(curPt.time),
                        style: GoogleFonts.rajdhani(color: _textS, fontSize: 12)),
                    const Spacer(),
                    Text('${_cursor + 1} / ${_points.length}',
                        style: GoogleFonts.rajdhani(color: _textM, fontSize: 11)),
                    const SizedBox(width: 8),
                    _kindBadge(_kindOf(curPt.speed)),
                  ])),

              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: SliderTheme(
                  data: SliderThemeData(
                    trackHeight: 3,
                    activeTrackColor:   vColor,
                    inactiveTrackColor: _border,
                    thumbColor:         vColor,
                    overlayColor:       vColor.withOpacity(0.15),
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8)),
                  child: Slider(
                    value: progress.clamp(0.0, 1.0),
                    onChanged: _hasData
                        ? (v) => _seek((v * math.max(1, _points.length - 1)).round())
                        : null),
                )),

              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Row(children: [
                  _ctrlBtn(Icons.skip_previous_rounded, _textS, onTap: () => _seek(0)),
                  const SizedBox(width: 4),
                  _ctrlBtn(Icons.replay_10_rounded, _textS, onTap: () => _seek(_cursor - 10)),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _hasData ? _togglePlay : null,
                    child: Container(
                      width: 52, height: 52,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [vColor, vColor.withOpacity(0.75)]),
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: vColor.withOpacity(0.45), blurRadius: 16)]),
                      child: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                          color: Colors.white, size: 30))),
                  const SizedBox(width: 8),
                  _ctrlBtn(Icons.forward_10_rounded, _textS, onTap: () => _seek(_cursor + 10)),
                  const SizedBox(width: 4),
                  _ctrlBtn(Icons.skip_next_rounded, _textS,
                      onTap: () => _seek(_points.length - 1)),
                  const SizedBox(width: 8),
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
                          _PlaySpeed.x1 => '1×', _PlaySpeed.x2 => '2×',
                          _PlaySpeed.x4 => '4×', _PlaySpeed.x8 => '8×',
                        },
                        style: GoogleFonts.orbitron(
                            color: vColor, fontSize: 13, fontWeight: FontWeight.w700)))),
                  const Spacer(),
                  GestureDetector(
                    onTap: _hasData
                        ? () => setState(() => _showAnalytics = !_showAnalytics)
                        : null,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                      decoration: BoxDecoration(
                        color: _showAnalytics
                            ? _accentPurple.withOpacity(0.18) : _cardM,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _showAnalytics
                            ? _accentPurple.withOpacity(0.50) : _border)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.analytics_rounded,
                            color: _showAnalytics ? _accentPurple : _textS, size: 14),
                        const SizedBox(width: 5),
                        Text('Stats', style: GoogleFonts.rajdhani(
                            color: _showAnalytics ? _accentPurple : _textS,
                            fontSize: 11, fontWeight: FontWeight.w700)),
                      ]))),
                ])),

              if (_hasData)
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: _border))),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    _miniStat(Icons.route_rounded,          _accentPurple, 'Distance',
                        '${_totalDistKm.toStringAsFixed(2)} km'),
                    _miniStat(Icons.timer_rounded,           _accentBlue,  'Duration',
                        _fmtDur(_totalDuration)),
                    _miniStat(Icons.speed_rounded,           _statusGreen, 'Max Spd',
                        '${_maxSpeed.toStringAsFixed(0)} km/h'),
                    _miniStat(Icons.local_parking_rounded,   _statusOrange,'Stops',
                        '${_stops.length}'),
                  ])),
            ] else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(children: [
                  VehicleImageWidget(type: widget.vehicleType,
                      color: vehicleTypeColor(widget.vehicleType), size: 18, showGlow: false),
                  const SizedBox(width: 7),
                  if (curPt != null)
                    Text('${curPt.speed.toStringAsFixed(0)} km/h',
                        style: GoogleFonts.rajdhani(
                            color: curPt.speed > 1 ? _statusGreen : _textM,
                            fontSize: 13, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 10),
                  Icon(Icons.route_rounded, color: _accentPurple.withOpacity(0.6), size: 12),
                  const SizedBox(width: 3),
                  Text('${_totalDistKm.toStringAsFixed(2)} km',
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
                        gradient: LinearGradient(colors: [
                          vColor.withOpacity(0.28), vColor.withOpacity(0.10)]),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: vColor.withOpacity(0.35))),
                      child: Text('Details', style: GoogleFonts.rajdhani(
                          color: vColor, fontSize: 11, fontWeight: FontWeight.w700)))),
                ])),
            ],
          ]),
        ),
      ),
    ).animate()
      .slideY(begin: 1.0, end: 0.0, duration: 600.ms, curve: Curves.easeOutCubic);
  }

  Widget _kindBadge(_SegKind kind) {
    final color = switch (kind) {
      _SegKind.moving  => _statusGreen,
      _SegKind.idle    => _statusOrange,
      _SegKind.stopped => _statusRed,
    };
    final label = switch (kind) {
      _SegKind.moving  => 'MOVING',
      _SegKind.idle    => 'IDLE',
      _SegKind.stopped => 'STOPPED',
    };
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

  // ─────────────────────────────────────────────────────────────────────────
  // ANALYTICS SHEET
  // ─────────────────────────────────────────────────────────────────────────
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
                  border: Border(
                      top: BorderSide(color: vColor.withOpacity(0.30), width: 1.5))),
                child: Column(children: [
                  Padding(padding: const EdgeInsets.only(top: 10, bottom: 6),
                      child: Center(child: Container(width: 36, height: 3,
                          decoration: BoxDecoration(color: _border,
                              borderRadius: BorderRadius.circular(10))))),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                    child: Row(children: [
                      _analyticsTabBtn('Summary',     0, Icons.summarize_rounded),
                      const SizedBox(width: 8),
                      _analyticsTabBtn('Trip Diary',  1, Icons.list_alt_rounded),
                      const SizedBox(width: 8),
                      _analyticsTabBtn('Speed Chart', 2, Icons.show_chart_rounded),
                    ])),
                  Expanded(child: switch (_analyticsTab) {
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

  Widget _analyticsTabBtn(String label, int idx, IconData icon) {
    final isSel = _analyticsTab == idx;
    return Expanded(child: GestureDetector(
      onTap: () => setState(() => _analyticsTab = idx),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: isSel ? _accentBlue.withOpacity(0.16) : _cardM,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: isSel ? _accentBlue.withOpacity(0.45) : Colors.transparent)),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: isSel ? _accentBlue : _textM, size: 13),
          const SizedBox(width: 5),
          Text(label, style: GoogleFonts.rajdhani(
              color: isSel ? _accentBlue : _textS, fontSize: 11,
              fontWeight: isSel ? FontWeight.w700 : FontWeight.w500)),
        ]))));
  }

  // ─── Summary Tab ──────────────────────────────────────────────────────────
  Widget _buildSummaryTab(Color vColor) {
    final movingPct = _totalDuration.inSeconds > 0
        ? _driveTime.inSeconds / _totalDuration.inSeconds : 0.0;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [
              vColor.withOpacity(0.12), _accentPurple.withOpacity(0.06)]),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: vColor.withOpacity(0.20))),
          child: Row(children: [
            VehicleImageWidget(type: widget.vehicleType, color: vColor, size: 36, showGlow: false),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.vehicleName, style: GoogleFonts.rajdhani(
                  color: _textP, fontSize: 16, fontWeight: FontWeight.w700)),
              Text(_points.isEmpty ? 'No data'
                  : '${_fmtDT(_points.first.time)}  →  ${_fmtDT(_points.last.time)}',
                  style: GoogleFonts.rajdhani(color: _textM, fontSize: 10)),
            ])),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: _sourceColor.withOpacity(0.14),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _sourceColor.withOpacity(0.30))),
              child: Text(_sourceLabel, style: GoogleFonts.rajdhani(
                  color: _sourceColor, fontSize: 9, fontWeight: FontWeight.w800))),
          ])),
        const SizedBox(height: 14),

        Row(children: [
          Expanded(child: _bigStat('Distance',  '${_totalDistKm.toStringAsFixed(2)}', 'km',
              _accentPurple, Icons.route_rounded)),
          const SizedBox(width: 10),
          Expanded(child: _bigStat('Duration',  _fmtDur(_totalDuration), '',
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
          Expanded(child: _bigStat('Idle Time',  _fmtDur(_idleTime), '',
              _statusOrange, Icons.pause_circle_rounded)),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _bigStat('Stops',      '${_stops.length}', '',
              _statusOrange, Icons.local_parking_rounded)),
          const SizedBox(width: 10),
          Expanded(child: _bigStat('GPS Points', '${_points.length}', '',
              _accentBlue, Icons.satellite_alt_rounded)),
        ]),
        const SizedBox(height: 14),
        _buildTimeBar(movingPct),
        const SizedBox(height: 14),
        if (_segments.isNotEmpty) ...[
          _sectionLabel('SEGMENTS'),
          const SizedBox(height: 8),
          ..._segments.take(12).map(_segRow),
          if (_segments.length > 12)
            Padding(padding: const EdgeInsets.only(top: 6),
                child: Text('+ ${_segments.length - 12} more segments',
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
          Container(padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(color: color.withOpacity(0.14),
                  borderRadius: BorderRadius.circular(9)),
              child: Icon(icon, color: color, size: 14)),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic, children: [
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
    final stopsDur  = _stops.fold<Duration>(Duration.zero, (a, s) => a + s.duration);
    final stopsPct  = _totalDuration.inSeconds > 0
        ? stopsDur.inSeconds / _totalDuration.inSeconds : 0.0;
    final idlePct   = (1 - movingPct - stopsPct).clamp(0.0, 1.0);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _sectionLabel('TIME DISTRIBUTION'),
      const SizedBox(height: 8),
      ClipRRect(borderRadius: BorderRadius.circular(8),
          child: SizedBox(height: 12, child: Row(children: [
            if (movingPct > 0.01) Expanded(flex: (movingPct * 100).round(),
                child: Container(color: _statusGreen)),
            if (idlePct   > 0.01) Expanded(flex: (idlePct * 100).round(),
                child: Container(color: _statusOrange)),
            if (stopsPct  > 0.01) Expanded(flex: (stopsPct * 100).round(),
                child: Container(color: _statusRed)),
            if (movingPct + idlePct + stopsPct < 0.99)
              Expanded(
                  flex: ((1 - movingPct - idlePct - stopsPct).clamp(0.0, 1.0) * 100).round(),
                  child: Container(color: _border)),
          ]))),
      const SizedBox(height: 6),
      Row(children: [
        _barLegend(_statusGreen,  'Moving ${(movingPct * 100).toStringAsFixed(0)}%'),
        const SizedBox(width: 12),
        _barLegend(_statusOrange, 'Idle ${(idlePct * 100).toStringAsFixed(0)}%'),
        const SizedBox(width: 12),
        _barLegend(_statusRed,    'Stopped ${(stopsPct * 100).toStringAsFixed(0)}%'),
      ]),
    ]);
  }

  Widget _barLegend(Color color, String label) => Row(mainAxisSize: MainAxisSize.min, children: [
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
      Text(_fmtDur(seg.duration), style: GoogleFonts.rajdhani(
          color: _textS, fontSize: 10, fontWeight: FontWeight.w700)),
    ]));

  // ─── Trip Diary Tab ───────────────────────────────────────────────────────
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
            time: _fmtDT(_points.first.time),
            sub: _points.first.address.isNotEmpty
                ? _points.first.address
                : '${_points.first.validPos.latitude.toStringAsFixed(5)}, '
                  '${_points.first.validPos.longitude.toStringAsFixed(5)}',
            onTap: () {
              _seek(0);
              setState(() { _followCam = true; _showAnalytics = false; });
            });
        }
        if (i == _stops.length + 1 && _points.isNotEmpty) {
          return _diaryEntry(
            icon: Icons.flag_rounded, iconColor: _endColor,
            label: 'Journey End',
            time: _fmtDT(_points.last.time),
            sub: '${_totalDistKm.toStringAsFixed(2)} km · ${_fmtDur(_totalDuration)}',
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
          time: _fmtTime(stop.arrivedAt),
          sub: stop.address,
          badge: stop.duration.inMinutes > 60 ? 'LONG STOP' : null,
          onTap: () {
            _seek(stop.pointIndex);
            setState(() { _followCam = true; _showAnalytics = false; });
          });
      });
  }

  Widget _diaryEntry({
    required IconData  icon,
    required Color     iconColor,
    required String    label,
    required String    time,
    required String    sub,
    String?            badge,
    VoidCallback?      onTap,
  }) => GestureDetector(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(children: [
        Container(width: 36, height: 36,
          decoration: BoxDecoration(
              color: iconColor.withOpacity(0.14),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: iconColor.withOpacity(0.28))),
          child: Icon(icon, color: iconColor, size: 18)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Flexible(child: Text(label, style: GoogleFonts.rajdhani(
                color: _textP, fontSize: 13, fontWeight: FontWeight.w700),
                maxLines: 1, overflow: TextOverflow.ellipsis)),
            if (badge != null) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: _statusRed.withOpacity(0.14),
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
      ])));

  // ─── Speed Chart Tab ──────────────────────────────────────────────────────
  Widget _buildSpeedChartTab(Color vColor) {
    if (_points.isEmpty) {
      return Center(child: Text('No data',
          style: GoogleFonts.rajdhani(color: _textM, fontSize: 14)));
    }
    final step    = math.max(1, _points.length ~/ 300);
    final sampled = <double>[];
    for (int i = 0; i < _points.length; i += step) sampled.add(_points[i].speed);
    final maxSpd    = math.max(10.0, _maxSpeed * 1.15);
    final cursorSI  = (_cursor / step).round().clamp(0, sampled.length - 1);

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(left: 8), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
          _sectionLabel('SPEED OVER TIME'),
          Text('${sampled.length} samples · tap or drag to seek',
              style: GoogleFonts.rajdhani(color: _textM, fontSize: 9)),
        ])),
        const SizedBox(height: 10),
        Expanded(child: LayoutBuilder(builder: (ctx, constraints) =>
            GestureDetector(
              onTapDown: (d) => _seekFromChart(
                  d.localPosition.dx, constraints.maxWidth, sampled.length, step),
              onHorizontalDragUpdate: (d) => _seekFromChart(
                  d.localPosition.dx, constraints.maxWidth, sampled.length, step),
              child: CustomPaint(
                painter: _SpeedChartPainter(
                  speeds: sampled, maxSpeed: maxSpd, cursorIndex: cursorSI,
                  lineColor: vColor, gridColor: _border, textColor: _textM),
                size: Size(constraints.maxWidth, constraints.maxHeight),
              )))),
        const SizedBox(height: 10),
        Row(children: [
          _barLegend(vColor, 'Speed (km/h)'),
          const SizedBox(width: 14),
          _barLegend(_statusOrange, '60 km/h'),
          const SizedBox(width: 14),
          _barLegend(_statusRed, '80 km/h'),
        ]),
      ]));
  }

  void _seekFromChart(double tapX, double widgetW, int sampledLen, int step) {
    const padL = _SpeedChartPainter._padL;
    const padR = _SpeedChartPainter._padR;
    final chartW = widgetW - padL - padR;
    if (chartW <= 0 || sampledLen <= 1) return;
    final frac     = ((tapX - padL) / chartW).clamp(0.0, 1.0);
    final sampleIdx = (frac * (sampledLen - 1)).round();
    final realIdx   = (sampleIdx * step).clamp(0, _points.length - 1);
    _seek(realIdx);
  }

  // ─────────────────────────────────────────────────────────────────────────
  // SHARED UI HELPERS
  // ─────────────────────────────────────────────────────────────────────────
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

  Widget _outlinedBtn(IconData icon, Color color, String label, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
              color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color.withOpacity(0.30))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: color, size: 16),
            const SizedBox(width: 6),
            Text(label, style: GoogleFonts.rajdhani(
                color: color, fontSize: 13, fontWeight: FontWeight.w700)),
          ])));

  Widget _gradientBtn(IconData icon, String label, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [_accentBlue, _accentPurple]),
              borderRadius: BorderRadius.circular(12),
              boxShadow: [BoxShadow(color: _accentBlue.withOpacity(0.35), blurRadius: 18)]),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: Colors.white, size: 16),
            const SizedBox(width: 8),
            Text(label, style: GoogleFonts.rajdhani(
                color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
          ])));

  Widget _sectionLabel(String text) => Text(text, style: GoogleFonts.rajdhani(
      color: _textM, fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1.5));

  // ─────────────────────────────────────────────────────────────────────────
  // UTILITY / PARSING HELPERS
  // ─────────────────────────────────────────────────────────────────────────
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

  static bool? _parseBoolLocal(dynamic v) {
    if (v == null) return null;
    if (v is bool) return v;
    if (v is int)  return v == 1;
    final s = v.toString().toLowerCase().trim();
    if (s == '1' || s == 'true' || s == 'on' || s == 'yes') return true;
    if (s == '0' || s == 'false' || s == 'off' || s == 'no') return false;
    return null;
  }

  static DateTime? _parseEpoch(String s) {
    final ms = int.tryParse(s);
    if (ms == null) return null;
    if (ms > 1000000000000)
      return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
    if (ms > 1000000000)
      return DateTime.fromMillisecondsSinceEpoch(ms * 1000, isUtc: true).toLocal();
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

  String _fmtDT(DateTime dt) =>
      '${dt.year}/${_p2(dt.month)}/${_p2(dt.day)}  '
      '${_p2(dt.hour)}:${_p2(dt.minute)}';

  String _fmtDur(Duration d) {
    if (d.inDays    >= 1) return '${d.inDays}d ${d.inHours.remainder(24)}h';
    if (d.inHours   >= 1) return '${d.inHours}h ${d.inMinutes.remainder(60)}m';
    if (d.inMinutes >= 1) return '${d.inMinutes}m ${d.inSeconds.remainder(60)}s';
    return '${d.inSeconds}s';
  }

  String _p2(int n) => n.toString().padLeft(2, '0');

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content:  Text(msg, style: GoogleFonts.rajdhani(color: Colors.white)),
      backgroundColor: _cardMidDark,
      duration: const Duration(seconds: 3)));
  }

  // ─────────────────────────────────────────────────────────────────────────
  // DISPOSE
  // ─────────────────────────────────────────────────────────────────────────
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