// lib/screens/live_tracking_screen.dart
//
// ✨ NVIQ Live Tracking — Production Release v3.1
//
// ✅ CHANGES (v3.1 over v3.0):
//   OSRM-1: Replaced Google Roads API (paid) with FREE OSRM public server.
//            No API key required. Polyline now follows actual roads.
//            Uses router.project-osrm.org — free, open source, India roads work.
//   OSRM-2: snapPoint()     → OSRM /nearest/v1/driving
//   OSRM-3: buildRoadPath() → OSRM /route/v1/driving with full GeoJSON geometry
//   OSRM-4: snapTrail()     → OSRM /match/v1/driving for historical trails
//   OSRM-5: isRoadSnapped badge always true (OSRM always available)
//
// ✅ CHANGES RETAINED (v3.0): REMOVE-1, REMOVE-2, PERSIST-1, PERSIST-2
// ✅ FIXES RETAINED (v2.9): CHANGE-1 … CHANGE-5, FIX-A … FIX-F

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:nviq_app/models/alert_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:nviq_app/providers/app_settings_provider.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/vehicle_model.dart';
import '../models/geofence_model.dart';
import '../providers/fleet_provider.dart';
import '../services/location_service.dart';
import '../services/persistent_sync_service.dart';
import 'alerts_screen.dart';
import 'trip_history_screen.dart';
import 'dashboard_screen.dart' hide vehicleTypeColor, VehicleImageWidget;
import 'geofence_screen.dart';
import 'playback_screen.dart';

// ── Palette ───────────────────────────────────────────────────────────────────
const _bgDark        = Color(0xff030309);
const _cardDark      = Color(0xff07070f);
const _cardMid       = Color(0xff0c0c1a);
const _accentBlue    = Color(0xff4f8ef7);
const _accentPurple  = Color(0xff7c5ff5);
const _statusGreen   = Color(0xff00e5a0);
const _statusOrange  = Color(0xffffb547);
const _statusRed     = Color(0xffff4f6a);
const _routeColor    = Color(0xff4f8ef7);
const _startColor    = Color(0xff00e5a0);
const _geofenceColor = Color(0xff4f8ef7);

const _labelColor    = Color(0xffffffff);
const _valueColor    = Color(0xffffffff);
const _subValueColor = Color(0xffe0eeff);
const _badgeText     = Color(0xffffffff);
const _dimLabel      = Color(0xffc8deff);

const _bgLight      = Color(0xfff0f2f8);
const _cardLight    = Color(0xffffffff);
const _cardMidLight = Color(0xfff5f7fc);
const _textDark     = Color(0xff101030);

// ── Timing ────────────────────────────────────────────────────────────────────
const _kPollMs        = 10000;
const _kMaxTrailPts   = 500;
const _kMinTrailDistM = 3.0;
const _kWanwayDataRefreshMs = 900000; // 15 min

// ─────────────────────────────────────────────────────────────────────────────
// OSRM CONFIG  (FREE — no API key needed)
// ─────────────────────────────────────────────────────────────────────────────
const _kOsrmBaseUrl         = 'https://router.project-osrm.org';
const _kRoadsMaxPts         = 80;
const _kRoadsSnapMinDistM   = 8.0;
const _kRoadsSnapCacheDistM = 15.0;

// ── Asset map ─────────────────────────────────────────────────────────────────
const _kVehicleAssets = <String, String>{
  'car':       'assets/images/car4.png',
  'truck':     'assets/images/truck.png',
  'bike':      'assets/images/motorcycle.png',
  'auto':      'assets/images/rikshaw.png',
  'bus':       'assets/images/bus.png',
  'van':       'assets/images/van.png',
  'ambulance': 'assets/images/ambulance.png',
  'tractor':   'assets/images/tractor.png',
};

// ── Map style JSON strings ────────────────────────────────────────────────────
const _kClearNightStyle = '''[
  {"elementType":"geometry","stylers":[{"color":"#0d0d1a"}]},
  {"elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#8fa8d0"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#080814","weight":3}]},
  {"featureType":"administrative","elementType":"geometry","stylers":[{"color":"#1a1a30"}]},
  {"featureType":"administrative.country","elementType":"labels.text.fill","stylers":[{"color":"#7ab0e8"}]},
  {"featureType":"administrative.locality","elementType":"labels.text.fill","stylers":[{"color":"#90b8f0"}]},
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

const _kBlueSteelStyle = '''[
  {"elementType":"geometry","stylers":[{"color":"#0a1628"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#a8c8f0"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#040c18","weight":3}]},
  {"featureType":"administrative.locality","elementType":"labels.text.fill","stylers":[{"color":"#98c8ff"}]},
  {"featureType":"landscape","elementType":"geometry","stylers":[{"color":"#0c1a2e"}]},
  {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#082014"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#203050"}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#0048b0"}]},
  {"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"color":"#0060e0","weight":2}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#061020"}]}
]''';

const _kVividDayStyle = '''[
  {"elementType":"geometry","stylers":[{"color":"#f5f5f5"}]},
  {"elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#303050"}]},
  {"featureType":"landscape","elementType":"geometry","stylers":[{"color":"#eeeeee"}]},
  {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#c8e8c8"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#ffffff"}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#ffd040"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#a0c8e8"}]}
]''';

const _kTerrainProStyle = '''[
  {"elementType":"geometry","stylers":[{"color":"#1a1208"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#d0b880"}]},
  {"featureType":"landscape","elementType":"geometry","stylers":[{"color":"#1c1508"}]},
  {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#0e1a06"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#3a2808"}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#905010"}]},
  {"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"color":"#c07020","weight":2}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#04101c"}]}
]''';

// ── Map style config ──────────────────────────────────────────────────────────
class _MapStyleConfig {
  final String   label;
  final IconData icon;
  final Color    accent;
  final String?  jsonStyle;
  final MapType  mapType;
  final bool     isLight;

  const _MapStyleConfig({
    required this.label,
    required this.icon,
    required this.accent,
    this.jsonStyle,
    this.mapType = MapType.normal,
    this.isLight = false,
  });
}

final _kMapStyles = [
  const _MapStyleConfig(label: 'Clear Night', icon: Icons.nights_stay_rounded,
      accent: Color(0xff4f8ef7), jsonStyle: _kClearNightStyle),
  const _MapStyleConfig(label: 'Blue Steel', icon: Icons.water_rounded,
      accent: Color(0xff2080ff), jsonStyle: _kBlueSteelStyle),
  const _MapStyleConfig(label: 'Vivid Day', icon: Icons.wb_sunny_rounded,
      accent: Color(0xff2040c0), jsonStyle: _kVividDayStyle, isLight: true),
  const _MapStyleConfig(label: 'Terrain', icon: Icons.landscape_rounded,
      accent: Color(0xffc07020), jsonStyle: _kTerrainProStyle),
  const _MapStyleConfig(label: 'Hybrid', icon: Icons.layers_rounded,
      accent: Color(0xffffb547), mapType: MapType.hybrid),
];

// ── Position record ───────────────────────────────────────────────────────────
class _PositionRecord {
  final LatLng   position;
  final double   speed;
  final double   heading;
  final DateTime gpsTime;
  final DateTime deviceTime;

  const _PositionRecord({
    required this.position,
    required this.speed,
    required this.heading,
    required this.gpsTime,
    required this.deviceTime,
  });

  Map<String, dynamic> toPlaybackPoint() => {
    'lat':        position.latitude,
    'lng':        position.longitude,
    'speed':      speed,
    'heading':    heading,
    'timestamp':  gpsTime.toIso8601String(),
    'deviceTime': deviceTime.toIso8601String(),
  };
}

// ─────────────────────────────────────────────────────────────────────────────
// ROAD SNAP SERVICE  — FREE OSRM (no API key, no cost)
// ─────────────────────────────────────────────────────────────────────────────
class _RoadSnapService {
  static final _RoadSnapService instance = _RoadSnapService._();
  _RoadSnapService._();

  final Map<String, LatLng>       _snapCache     = {};
  final Map<String, List<LatLng>> _roadPathCache = {};
  final Set<String>               _inFlight      = {};

  // ── Snap a single point to nearest road via OSRM /nearest ────────────────
  Future<LatLng> snapPoint({
    required String vehicleId,
    required LatLng raw,
    required LatLng fallback,
  }) async {
    final cached = _snapCache[vehicleId];
    if (cached != null && _distM(cached, raw) < _kRoadsSnapCacheDistM) {
      return cached;
    }
    if (_inFlight.contains('snap_$vehicleId')) return cached ?? fallback;
    _inFlight.add('snap_$vehicleId');

    try {
      final uri = Uri.parse(
        '$_kOsrmBaseUrl/nearest/v1/driving'
        '/${raw.longitude},${raw.latitude}?number=1',
      );
      final resp = await http
          .get(uri, headers: {'User-Agent': 'NVIQTracker/3.1'})
          .timeout(const Duration(seconds: 5));

      if (resp.statusCode == 200) {
        final body      = jsonDecode(resp.body) as Map<String, dynamic>;
        final waypoints = body['waypoints'] as List<dynamic>?;
        if (waypoints != null && waypoints.isNotEmpty) {
          final loc     = waypoints.first['location'] as List<dynamic>;
          final snapped = LatLng(
            (loc[1] as num).toDouble(),
            (loc[0] as num).toDouble(),
          );
          _snapCache[vehicleId] = snapped;
          return snapped;
        }
      }
    } catch (e) {
      debugPrint('⚠️ OSRM snapPoint error [$vehicleId]: $e');
    } finally {
      _inFlight.remove('snap_$vehicleId');
    }
    return cached ?? fallback;
  }

  // ── Build road-following path via OSRM /route ─────────────────────────────
  Future<List<LatLng>> buildRoadPath({
    required String vehicleId,
    required LatLng from,
    required LatLng to,
  }) async {
    final straight = [from, to];
    if (_distM(from, to) < _kRoadsSnapMinDistM) return straight;
    if (_inFlight.contains('path_$vehicleId')) {
      return _roadPathCache[vehicleId] ?? straight;
    }
    _inFlight.add('path_$vehicleId');

    try {
      final uri = Uri.parse(
        '$_kOsrmBaseUrl/route/v1/driving'
        '/${from.longitude},${from.latitude}'
        ';${to.longitude},${to.latitude}'
        '?overview=full&geometries=geojson&steps=false',
      );
      final resp = await http
          .get(uri, headers: {'User-Agent': 'NVIQTracker/3.1'})
          .timeout(const Duration(seconds: 6));

      if (resp.statusCode == 200) {
        final body   = jsonDecode(resp.body) as Map<String, dynamic>;
        final routes = body['routes'] as List<dynamic>?;
        if (routes != null && routes.isNotEmpty) {
          final geometry = routes.first['geometry'] as Map<String, dynamic>;
          final coords   = geometry['coordinates'] as List<dynamic>;
          if (coords.length >= 2) {
            final road = coords.map((c) {
              final pt = c as List<dynamic>;
              return LatLng(
                (pt[1] as num).toDouble(),
                (pt[0] as num).toDouble(),
              );
            }).toList();
            _roadPathCache[vehicleId] = road;
            _snapCache[vehicleId]     = road.last;
            return road;
          }
        }
      }
    } catch (e) {
      debugPrint('⚠️ OSRM buildRoadPath error [$vehicleId]: $e');
    } finally {
      _inFlight.remove('path_$vehicleId');
    }
    return _roadPathCache[vehicleId] ?? straight;
  }

  // ── Snap historical trail via OSRM /match ────────────────────────────────
  Future<List<LatLng>> snapTrail(List<LatLng> rawTrail) async {
    if (rawTrail.length < 2) return rawTrail;

    final result = <LatLng>[];

    for (int i = 0; i < rawTrail.length - 1; i += _kRoadsMaxPts - 1) {
      final end   = (i + _kRoadsMaxPts).clamp(0, rawTrail.length);
      final chunk = rawTrail.sublist(i, end);
      if (chunk.length < 2) { result.addAll(chunk); continue; }

      try {
        final coords = chunk
            .map((p) => '${p.longitude},${p.latitude}')
            .join(';');
        final uri = Uri.parse(
          '$_kOsrmBaseUrl/match/v1/driving/$coords'
          '?overview=full&geometries=geojson&tidy=true',
        );
        final resp = await http
            .get(uri, headers: {'User-Agent': 'NVIQTracker/3.1'})
            .timeout(const Duration(seconds: 10));

        if (resp.statusCode == 200) {
          final body      = jsonDecode(resp.body) as Map<String, dynamic>;
          final matchings = body['matchings'] as List<dynamic>?;
          if (matchings != null && matchings.isNotEmpty) {
            for (final m in matchings) {
              final geometry = m['geometry'] as Map<String, dynamic>;
              final pts      = geometry['coordinates'] as List<dynamic>;
              for (final p in pts) {
                final pt = p as List<dynamic>;
                result.add(LatLng(
                  (pt[1] as num).toDouble(),
                  (pt[0] as num).toDouble(),
                ));
              }
            }
            continue;
          }
        }
      } catch (_) {}

      result.addAll(chunk);
    }

    return result.isEmpty ? rawTrail : result;
  }

  // ── Haversine distance in metres ──────────────────────────────────────────
  static double _distM(LatLng a, LatLng b) {
    const r  = 6371000.0;
    final dL = (b.latitude  - a.latitude)  * math.pi / 180;
    final dG = (b.longitude - a.longitude) * math.pi / 180;
    final s  = math.sin(dL / 2);
    final t  = math.sin(dG / 2);
    return 2 * r * math.asin(math.sqrt(
        s * s + math.cos(a.latitude  * math.pi / 180) *
                math.cos(b.latitude  * math.pi / 180) * t * t));
  }

 void clearVehicle(String vehicleId) {
    _snapCache.remove(vehicleId);
    _roadPathCache.remove(vehicleId);
  }

  bool hasSnap(String vehicleId) => _snapCache.containsKey(vehicleId);
}

// ─────────────────────────────────────────────────────────────────────────────
// ROAD-FOLLOWING INTERPOLATOR  (CHANGE-5 retained, unchanged)
// ─────────────────────────────────────────────────────────────────────────────
class _RoadInterpolator {
  List<LatLng> roadPath;
  double fromHeading, toHeading, currentHeading;
  LatLng currentPos;
  int    startMs;
  final  int durationMs;

  late List<double> _cumDist;
  late double       _totalDist;

  _RoadInterpolator({
    required this.roadPath,
    required this.fromHeading,
    required this.toHeading,
    required this.startMs,
    this.durationMs = _kPollMs,
  })  : currentPos     = roadPath.first,
        currentHeading = fromHeading {
    _buildCumDist();
  }

  void _buildCumDist() {
    _cumDist = [0.0];
    for (int i = 1; i < roadPath.length; i++) {
      _cumDist.add(_cumDist.last +
          _RoadSnapService._distM(roadPath[i - 1], roadPath[i]));
    }
    _totalDist = _cumDist.last;
  }

  bool tick() {
    final t = ((DateTime.now().millisecondsSinceEpoch - startMs) / durationMs)
        .clamp(0.0, 1.0);
    final e = t < 0.5 ? 2 * t * t : -1 + (4 - 2 * t) * t;

    if (_totalDist < 0.5 || roadPath.length < 2) {
      currentPos = LatLng(
        roadPath.first.latitude  + (roadPath.last.latitude  - roadPath.first.latitude)  * e,
        roadPath.first.longitude + (roadPath.last.longitude - roadPath.first.longitude) * e,
      );
    } else {
      final targetDist = _totalDist * e;
      int seg = 0;
      for (int i = 1; i < _cumDist.length; i++) {
        if (_cumDist[i] >= targetDist) { seg = i - 1; break; }
        seg = i - 1;
      }
      seg = seg.clamp(0, roadPath.length - 2);
      final segLen = _cumDist[seg + 1] - _cumDist[seg];
      final segT   = segLen < 0.001 ? 0.0 : (targetDist - _cumDist[seg]) / segLen;
      final a = roadPath[seg];
      final b = roadPath[seg + 1];
      currentPos = LatLng(
        a.latitude  + (b.latitude  - a.latitude)  * segT,
        a.longitude + (b.longitude - a.longitude) * segT,
      );
      final dLat = b.latitude  - a.latitude;
      final dLng = b.longitude - a.longitude;
      if (dLat.abs() > 0.000001 || dLng.abs() > 0.000001) {
        currentHeading = (math.atan2(dLng, dLat) * 180 / math.pi + 360) % 360;
      }
    }

    double dH = toHeading - currentHeading;
    if (dH >  180) dH -= 360;
    if (dH < -180) dH += 360;
    currentHeading = (currentHeading + dH * e * 0.3) % 360;

    return t < 1.0;
  }

  void retarget({required List<LatLng> newRoadPath, required double newToHeading}) {
    final safeStart = currentPos;
    if (newRoadPath.length >= 2) {
      roadPath = [safeStart, ...newRoadPath.skip(1)];
    } else if (newRoadPath.length == 1) {
      roadPath = [safeStart, newRoadPath.first];
    } else {
      return;
    }
    fromHeading = currentHeading;
    toHeading   = newToHeading;
    startMs     = DateTime.now().millisecondsSinceEpoch;
    _buildCumDist();
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// PNG MAP ICON GENERATOR  (CHANGE-4 retained, unchanged)
// ─────────────────────────────────────────────────────────────────────────────
class _PngMapIcon {
  static final Map<String, BitmapDescriptor> _cache = {};

  static Future<BitmapDescriptor> build({
    required String type,
    required Color  bodyColor,
    required bool   active,
    required String statusKey,
    double headingDeg = 0,
  }) async {
    final bucket   = ((headingDeg % 360) / 5).round() * 5;
    final cacheKey = '${type}_${bodyColor.value}_${active ? 1 : 0}_${statusKey}_$bucket';
    if (_cache.containsKey(cacheKey)) return _cache[cacheKey]!;

    final sz   = active ? 120.0 : 90.0;
    final half = sz / 2;
    final rad  = bucket * math.pi / 180.0;

    final normalizedType = _PngMapIcon._normalizeVehicleType(type);
    final assetPath = _kVehicleAssets[normalizedType] ?? _kVehicleAssets['car']!;

    ui.Image? pngImage;
    try {
      final data  = await rootBundle.load(assetPath);
      final codec = await ui.instantiateImageCodec(
          data.buffer.asUint8List(),
          targetWidth:  sz.toInt(),
          targetHeight: sz.toInt());
      pngImage = (await codec.getNextFrame()).image;
    } catch (_) {}

    final rec    = ui.PictureRecorder();
    final canvas = Canvas(rec, Rect.fromLTWH(0, 0, sz, sz));

    if (pngImage != null) {
      canvas.save();
      canvas.translate(half, half);
      canvas.rotate(rad);
      canvas.translate(-half, -half);
      final imgSz  = sz * 0.85;
      final offset = (sz - imgSz) / 2;
      canvas.drawImageRect(
        pngImage,
        Rect.fromLTWH(0, 0, pngImage.width.toDouble(), pngImage.height.toDouble()),
        Rect.fromLTWH(offset + 2.0, offset + 2.0, imgSz, imgSz),
        Paint()
          ..colorFilter = ColorFilter.mode(
              Colors.black.withOpacity(0.40), BlendMode.srcATop)
          ..filterQuality = FilterQuality.high,
      );
      canvas.drawImageRect(
        pngImage,
        Rect.fromLTWH(0, 0, pngImage.width.toDouble(), pngImage.height.toDouble()),
        Rect.fromLTWH(offset, offset, imgSz, imgSz),
        Paint()..filterQuality = FilterQuality.high,
      );
      canvas.restore();
    } else {
      canvas.save();
      canvas.translate(half, half);
      canvas.rotate(rad);
      canvas.translate(-half, -half);
      final tp = TextPainter(
        text: TextSpan(
          text: type.substring(0, 1).toUpperCase(),
          style: TextStyle(
              color: bodyColor, fontSize: sz * 0.30, fontWeight: FontWeight.bold),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(half - tp.width / 2, half - tp.height / 2));
      canvas.restore();
    }

    if (statusKey != 'offline') {
      final dotColor = statusKey == 'moving' ? _statusGreen : _statusOrange;
      final dotR  = sz * 0.09;
      final dotCx = sz * 0.78;
      final dotCy = sz * 0.78;
      canvas.drawCircle(Offset(dotCx, dotCy), dotR + 1.5,
          Paint()..color = Colors.white);
      canvas.drawCircle(Offset(dotCx, dotCy), dotR,
          Paint()..color = dotColor);
    }

    final img   = await rec.endRecording().toImage(sz.toInt(), sz.toInt());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    final desc  = BitmapDescriptor.fromBytes(bytes!.buffer.asUint8List());
    _cache[cacheKey] = desc;
    return desc;
  }

  static String _normalizeVehicleType(String type) {
    final t = type.toLowerCase().trim();
    const aliases = <String, String>{
      'motorcycle':    'bike',
      'moto':          'bike',
      'two_wheeler':   'bike',
      'twowheeler':    'bike',
      'rikshaw':       'auto',
      'rickshaw':      'auto',
      'autorickshaw':  'auto',
      'auto_rickshaw': 'auto',
      'three_wheeler': 'auto',
      'minibus':       'bus',
      'microbus':      'bus',
      'pickup':        'truck',
      'lorry':         'truck',
      'suv':           'car',
      'sedan':         'car',
      'hatchback':     'car',
    };
    return aliases[t] ?? t;
  }

  static void clearCache() => _cache.clear();
}

// ── Coordinate validator ──────────────────────────────────────────────────────
class _CoordValidator {
  static const _minLat = 6.0, _maxLat = 37.6;
  static const _minLng = 68.0, _maxLng = 97.5;

  LatLng? _lastGood;
  bool    _hasFirstFix = false;

  LatLng? validate(double lat, double lng) {
    if (lat.isNaN || lng.isNaN || lat.isInfinite || lng.isInfinite) return null;
    if (lat == 0.0 && lng == 0.0) return null;
    if (lat < _minLat || lat > _maxLat || lng < _minLng || lng > _maxLng) return null;

    final pos = LatLng(lat, lng);
    if (!_hasFirstFix) {
      _hasFirstFix = true;
      _lastGood    = pos;
      return pos;
    }
    _lastGood = pos;
    return pos;
  }

  void reset() {
    _lastGood    = null;
    _hasFirstFix = false;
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

// ── Kalman filter ─────────────────────────────────────────────────────────────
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

  void reset() {
    _init = false;
    _warmupBuffer.clear();
    _latEst = 0; _lngEst = 0;
    _latP = 1; _lngP = 1;
  }
}

// ── Heading calculator ────────────────────────────────────────────────────────
class _HeadingCalc {
  LatLng? _prev;
  double update(LatLng next, double fallback) {
    final prev = _prev; _prev = next;
    if (prev == null) return fallback;
    final dLat = next.latitude  - prev.latitude;
    final dLng = next.longitude - prev.longitude;
    if (dLat.abs() < 0.000027 && dLng.abs() < 0.000027) return fallback;
    return (math.atan2(dLng, dLat) * 180.0 / math.pi + 360) % 360;
  }
}

// ── Per-vehicle runtime state ─────────────────────────────────────────────────
class _VState {
  final LatLng   position, smoothPos;
  final double   heading, speed;
  final VehicleStatus status;
  final bool     isOnline;
  final DateTime lastSeen, installDate, lastFixTime;
  final Duration parkedFor;
  final double   distanceKm, todayDistanceKm;
  final double   maxSpeedKmh, batteryVoltage;
  final int      stopCount;
  final bool     ignitionOn;
  final bool     todayDistFromBackend;
  final int      todayEngineSeconds;
  final bool     ignitionRawReceived;

  const _VState({
    required this.position,  required this.smoothPos,
    required this.heading,   required this.speed,
    required this.status,    required this.isOnline,
    required this.lastSeen,
    DateTime? installDate,   DateTime? lastFixTime,
    this.parkedFor            = Duration.zero,
    this.distanceKm           = 0.0,
    this.todayDistanceKm      = 0.0,
    this.maxSpeedKmh          = 0.0,
    this.stopCount            = 0,
    this.batteryVoltage       = 0.0,
    this.ignitionOn           = false,
    this.todayDistFromBackend = false,
    this.todayEngineSeconds   = 0,
    this.ignitionRawReceived  = false,
  })  : installDate = installDate ?? lastSeen,
        lastFixTime = lastFixTime ?? lastSeen;

  _VState copyWith({
    LatLng? position,       LatLng? smoothPos,
    double? heading,        double? speed,
    VehicleStatus? status,  bool? isOnline,
    DateTime? lastSeen,     DateTime? installDate, DateTime? lastFixTime,
    Duration? parkedFor,
    double? distanceKm,     double? todayDistanceKm,
    double? maxSpeedKmh,    int? stopCount,
    double? batteryVoltage, bool? ignitionOn,
    bool? todayDistFromBackend,
    int?  todayEngineSeconds,
    bool? ignitionRawReceived,
  }) => _VState(
    position:             position             ?? this.position,
    smoothPos:            smoothPos            ?? this.smoothPos,
    heading:              heading              ?? this.heading,
    speed:                speed                ?? this.speed,
    status:               status               ?? this.status,
    isOnline:             isOnline             ?? this.isOnline,
    lastSeen:             lastSeen             ?? this.lastSeen,
    installDate:          installDate          ?? this.installDate,
    lastFixTime:          lastFixTime          ?? this.lastFixTime,
    parkedFor:            parkedFor            ?? this.parkedFor,
    distanceKm:           distanceKm           ?? this.distanceKm,
    todayDistanceKm:      todayDistanceKm      ?? this.todayDistanceKm,
    maxSpeedKmh:          maxSpeedKmh          ?? this.maxSpeedKmh,
    stopCount:            stopCount            ?? this.stopCount,
    batteryVoltage:       batteryVoltage       ?? this.batteryVoltage,
    ignitionOn:           ignitionOn           ?? this.ignitionOn,
    todayDistFromBackend: todayDistFromBackend ?? this.todayDistFromBackend,
    todayEngineSeconds:   todayEngineSeconds   ?? this.todayEngineSeconds,
    ignitionRawReceived:  ignitionRawReceived  ?? this.ignitionRawReceived,
  );

  bool get isMoving => status == VehicleStatus.moving && isOnline;
  bool get isIdle   => status == VehicleStatus.idle   && isOnline;
  bool get isParked => status == VehicleStatus.parked || !isOnline;
  LatLng get displayPos => smoothPos;
  double get todayEngineHours => todayEngineSeconds / 3600.0;
}

// ── Icon cache key ────────────────────────────────────────────────────────────
class _IconKey {
  final String type;
  final bool   active;
  final String status;
  final int    headingBucket;
  const _IconKey(this.type, this.active, this.status, this.headingBucket);

  @override
  bool operator ==(Object o) =>
      o is _IconKey && o.type == type && o.active == active &&
      o.status == status && o.headingBucket == headingBucket;

  @override
  int get hashCode => Object.hash(type, active, status, headingBucket);
}

// ═════════════════════════════════════════════════════════════════════════════
// SCREEN
// ═════════════════════════════════════════════════════════════════════════════
class LiveTrackingScreen extends StatefulWidget {
  final String? selectedVehicleId;
  const LiveTrackingScreen({
    super.key,
    this.selectedVehicleId,
    required List<dynamic> vehicles,
    required String vehicleId,
  });

  @override
  State<LiveTrackingScreen> createState() => _LiveTrackingScreenState();
}

class _LiveTrackingScreenState extends State<LiveTrackingScreen>
    with TickerProviderStateMixin {

  // ── FIX-A: GCJ-02 flag ──────────────────────────────────────────────────
  static const bool _kDeviceUsesGcj02 = false;

  static const _kA  = 6378245.0;
  static const _kEE = 0.00669342162296594323;

  static bool _isOutOfChina(double lat, double lng) {
    if (lng < 72.004 || lng > 137.8347 || lat < 0.8293 || lat > 55.8271) return true;
    if (lat >= 6.0 && lat <= 37.6 && lng >= 68.0 && lng <= 97.5) return true;
    return false;
  }

  static double _transformLat(double x, double y) {
    double ret = -100.0 + 2.0*x + 3.0*y + 0.2*y*y + 0.1*x*y + 0.2*math.sqrt(x.abs());
    ret += (20.0*math.sin(6.0*x*math.pi) + 20.0*math.sin(2.0*x*math.pi)) * 2.0/3.0;
    ret += (20.0*math.sin(y*math.pi) + 40.0*math.sin(y/3.0*math.pi)) * 2.0/3.0;
    ret += (160.0*math.sin(y/12.0*math.pi) + 320*math.sin(y*math.pi/30.0)) * 2.0/3.0;
    return ret;
  }

  static double _transformLng(double x, double y) {
    double ret = 300.0 + x + 2.0*y + 0.1*x*x + 0.1*x*y + 0.1*math.sqrt(x.abs());
    ret += (20.0*math.sin(6.0*x*math.pi) + 20.0*math.sin(2.0*x*math.pi)) * 2.0/3.0;
    ret += (20.0*math.sin(x*math.pi) + 40.0*math.sin(x/3.0*math.pi)) * 2.0/3.0;
    ret += (150.0*math.sin(x/12.0*math.pi) + 300.0*math.sin(x/30.0*math.pi)) * 2.0/3.0;
    return ret;
  }

  static LatLng _gcj02ToWgs84(double lat, double lng) {
    if (_isOutOfChina(lat, lng)) return LatLng(lat, lng);
    double dLat = _transformLat(lng - 105.0, lat - 35.0);
    double dLng = _transformLng(lng - 105.0, lat - 35.0);
    final radLat    = lat / 180.0 * math.pi;
    double magic    = math.sin(radLat);
    magic           = 1 - _kEE * magic * magic;
    final sqrtMagic = math.sqrt(magic);
    dLat = (dLat * 180.0) / (((_kA * (1 - _kEE)) / (magic * sqrtMagic)) * math.pi);
    dLng = (dLng * 180.0) / ((_kA / sqrtMagic) * math.cos(radLat) * math.pi);
    return LatLng(lat - dLat, lng - dLng);
  }

  static LatLng _applyOffset(double rawLat, double rawLng) {
    if (!_kDeviceUsesGcj02) return LatLng(rawLat, rawLng);
    return _gcj02ToWgs84(rawLat, rawLng);
  }

  // ── Ignition parser ───────────────────────────────────────────────────────
  static (bool ignition, bool found) _parseIgnition(Map<String, dynamic> data) {
    const ignitionKeys = [
      'acc','ACC','accStatus','acc_status',
      'ignition','IGN','ign','ignitionOn','ignition_on',
      'ignitionStatus','ignition_status',
      'engine','engineOn','engine_on','engineStatus','engine_status',
      'power','powerOn','power_on',
      'input1','INPUT1','io1','IO1','din1','DIN1',
      'io239','io238','io85','io86','io24',
      'vehicle_status','vehicleStatus','status_ignition',
    ];
    for (final k in ignitionKeys) {
      final v = data[k];
      if (v == null) continue;
      if (v is bool)   return (v, true);
      if (v is int)    return (v == 1, true);
      if (v is double) return (v >= 1.0, true);
      final s = v.toString().toLowerCase().trim();
      if (s == '1' || s == 'on'  || s == 'true'  || s == 'yes' ||
          s == 'active' || s == 'running' || s == 'moving' || s == 'online') {
        return (true, true);
      }
      if (s == '0' || s == 'off' || s == 'false' || s == 'no' ||
          s == 'inactive' || s == 'stopped' || s == 'parked' || s == 'static') {
        return (false, true);
      }
    }
    for (final wrapper in ['io','params','data','attributes','ext']) {
      final sub = data[wrapper];
      if (sub is Map<String, dynamic>) {
        final (ign, found) = _parseIgnition(sub);
        if (found) return (ign, true);
      }
    }
    return (false, false);
  }

  // ── Persistent engine hours ───────────────────────────────────────────────
  SharedPreferences? _prefs;
  final Map<String, int>      _todayEngineSecsLocal = {};
  final Map<String, DateTime> _lastIgnOnTime        = {};
  final Map<String, bool>     _prevIgnState         = {};

  // ── PERSIST-1: Today distance persisted per vehicle per day ───────────────
  final Map<String, double> _todayKmLocal = {};

  String _todayKmKey(String vehicleId) {
    final d = _todayDateStr();
    return 'nviq_today_km_${vehicleId}_$d';
  }

  String _todayDateStr() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  double _loadPersistedTodayKm(String vehicleId) {
    try { return _prefs?.getDouble(_todayKmKey(vehicleId)) ?? 0.0; } catch (_) { return 0.0; }
  }

  Future<void> _saveTodayKm(String vehicleId, double km) async {
    try { await _prefs?.setDouble(_todayKmKey(vehicleId), km); } catch (_) {}
  }

  void _addTodayKmDelta(String vehicleId, double deltaKm) {
    if (deltaKm <= 0) return;
    final current = _todayKmLocal[vehicleId] ?? _loadPersistedTodayKm(vehicleId);
    final newVal  = current + deltaKm;
    _todayKmLocal[vehicleId] = newVal;
    _saveTodayKm(vehicleId, newVal);
    if (_states.containsKey(vehicleId)) {
      _states[vehicleId] = _states[vehicleId]!.copyWith(todayDistanceKm: newVal);
    }
  }

  void _reconcileTodayKm(String vehicleId, double backendKm) {
    if (backendKm <= 0) return;
    final current = _todayKmLocal[vehicleId] ?? _loadPersistedTodayKm(vehicleId);
    if (backendKm > current) {
      _todayKmLocal[vehicleId] = backendKm;
      _saveTodayKm(vehicleId, backendKm);
      if (_states.containsKey(vehicleId)) {
        _states[vehicleId] = _states[vehicleId]!.copyWith(
          todayDistanceKm:      backendKm,
          todayDistFromBackend: true,
        );
      }
    }
  }

  String _engineSecsKey(String vehicleId) {
    final d = _todayDateStr();
    return 'nviq_eng_secs_${vehicleId}_$d';
  }

  Future<void> _initPrefs() async {
    try { _prefs = await SharedPreferences.getInstance(); } catch (e) {
      debugPrint('⚠️ SharedPreferences init error: $e');
    }
  }

  int _loadPersistedEngineSecs(String vehicleId) {
    try { return _prefs?.getInt(_engineSecsKey(vehicleId)) ?? 0; } catch (_) { return 0; }
  }

  Future<void> _saveEngineSecs(String vehicleId, int secs) async {
    try { await _prefs?.setInt(_engineSecsKey(vehicleId), secs); } catch (_) {}
  }
  // ── PERSIST-PARKED: Park start timestamp ─────────────────────────────────
  String _parkedSinceKey(String vehicleId) => 'nviq_parked_since_$vehicleId';

  Future<void> _saveParkedSince(String vehicleId, DateTime? since) async {
    try {
      if (since == null) {
        await _prefs?.remove(_parkedSinceKey(vehicleId));
      } else {
        await _prefs?.setString(_parkedSinceKey(vehicleId), since.toIso8601String());
      }
    } catch (_) {}
  }

  DateTime? _loadPersistedParkedSince(String vehicleId) {
    try {
      final s = _prefs?.getString(_parkedSinceKey(vehicleId));
      if (s == null) return null;
      return DateTime.tryParse(s);
    } catch (_) { return null; }
  }

  Duration _getPersistedParkedFor(String vehicleId) {
    final since = _loadPersistedParkedSince(vehicleId);
    if (since == null) return Duration.zero;
    final elapsed = DateTime.now().difference(since);
    if (elapsed.inDays > 30) return Duration.zero;
    return elapsed;
  }

  void _tickEngineHours(String vehicleId) {
    final current = _todayEngineSecsLocal[vehicleId] ?? _loadPersistedEngineSecs(vehicleId);
    final newVal  = current + 1;
    _todayEngineSecsLocal[vehicleId] = newVal;
    _saveEngineSecs(vehicleId, newVal);
    if (_states.containsKey(vehicleId)) {
      _states[vehicleId] = _states[vehicleId]!.copyWith(todayEngineSeconds: newVal);
    }
  }

void _onIgnitionChanged(String vehicleId, bool nowOn, {DateTime? eventTime}) {
    final wasOn = _prevIgnState[vehicleId] ?? false;
    if (wasOn == nowOn) return;
    _prevIgnState[vehicleId] = nowOn;
    final ts = eventTime ?? DateTime.now();
    if (!nowOn) {
      // Engine just turned OFF — save park start using GPS event time, not device now
      // This correctly reflects when the car actually stopped, not when app processed it
      final existingSince = _loadPersistedParkedSince(vehicleId);
      if (existingSince == null) {
        _saveParkedSince(vehicleId, ts);
      }
      // Accumulate engine hours for the session that just ended
      final last = _lastIgnOnTime[vehicleId];
      if (last != null) {
        final elapsed = ts.difference(last).inSeconds.clamp(0, _kPollMs ~/ 1000 * 2);
        final current = _todayEngineSecsLocal[vehicleId] ?? _loadPersistedEngineSecs(vehicleId);
        final newVal  = current + elapsed;
        _todayEngineSecsLocal[vehicleId] = newVal;
        _saveEngineSecs(vehicleId, newVal);
        _lastIgnOnTime.remove(vehicleId);
      }
    } else {
      // Engine just turned ON — clear park timestamp
      _saveParkedSince(vehicleId, null);
      _lastIgnOnTime[vehicleId] = ts;
    }
  }

  // ── Map / markers ─────────────────────────────────────────────────────────
  GoogleMapController? _mapCtrl;
  Timer? _camTimer;
  bool   _mapReady  = false;
  bool   _followCam = true;

  final Map<String, _VState>            _states      = {};
  final Map<String, Marker>             _markerCache = {};
  final Map<_IconKey, BitmapDescriptor> _iconCache   = {};
  final Set<_IconKey>                   _building    = {};

  Set<Marker>? _markerSnap;
  bool         _markersDirty = true;
  Set<Circle>  _glowCircles  = {};

  final Map<String, List<LatLng>> _trails    = {};
  Set<Polyline>                   _polylines = {};
  final Map<String, Marker>       _startPins = {};
  BitmapDescriptor?               _startPinIcon;

  final Map<String, List<_PositionRecord>> _liveRecords = {};

  final Map<String, _KalmanLatLng>   _kalman     = {};
  final Map<String, _HeadingCalc>    _headCalc   = {};
  final Map<String, _CoordValidator> _validators = {};

  final Map<String, _RoadInterpolator> _roadInterps = {};
  Ticker? _ticker;

  final Map<String, LatLng> _lastKalmanPos = {};

  String? _activeId;
  bool    _panelExpanded   = false;
  bool    _trafficEnabled  = false;
  int     _mapStyleIdx     = 0;
  bool    _sidebarOpen     = false;
  bool    _showStylePicker = false;

  late AnimationController _pulseCtrl;
  late AnimationController _glowCtrl;

  Timer? _engineTimer;
  Timer? _glowTimer;
  Timer? _wanwayDataTimer;
  Timer? _clockTimer;
  final ValueNotifier<void> _driveTick = ValueNotifier(null);

  FleetProvider?     _fleet;
  late PersistentSyncService _persistentSync;
  bool _coldStartHydrated = false;

  final Set<String> _seededVehicleIds = {};

  static const _kFallbackCenter = LatLng(20.5937, 78.9629);
  static const _kFallbackZoom   = 5.0;

  final Map<String, String> _geocodeCache    = {};
  final Map<String, LatLng> _geocodeCachePos = {};
  final Set<String>         _geocodeInFlight = {};

  final Map<String, LatLng> _lastGeocodedPos = {};
  static const _kGeocodeMinDistM = 30.0;

  List<GeofenceModel>     _geofences      = [];
  final Map<String, bool> _geofenceInside = {};

  final Map<String, DateTime> _installDateCache   = {};
  final Set<String>           _installDateFetched = {};
  final Map<String, DateTime> _lastFixTimeCache   = {};

  final Map<String, double> _wanwayTodayKm      = {};
  final Map<String, double> _wanwayEngineHours   = {};
  final Set<String>         _wanwayFetchInFlight = {};

  // ── INIT ──────────────────────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    _geocodeCache.clear();
    _geocodeCachePos.clear();
    _pulseCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 2))
        ..repeat(reverse: true);
    _glowCtrl  = AnimationController(vsync: this, duration: const Duration(seconds: 2))
        ..repeat(reverse: true);
    _ticker = createTicker(_onTick)..start();
    _preloadBaseIcons();
    _startGlowAnimation();

    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await _initPrefs();

      _persistentSync = PersistentSyncService();
      try { await _persistentSync.initialize(); } catch (_) {}

      _fleet    = context.read<FleetProvider>();
      _activeId = widget.selectedVehicleId ??
          (_fleet!.vehicles.isNotEmpty ? _fleet!.vehicles.first.id : null);

      for (final v in _fleet!.vehicles) {
        final saved = _loadPersistedTodayKm(v.id);
        if (saved > 0) _todayKmLocal[v.id] = saved;
      }

      await _fetchAllWanwayData(_fleet!.vehicles);
      _seedStates(_fleet!.vehicles);
      await _hydrateColdStartData(_fleet!.vehicles);
      _fetchAllInstallDates(_fleet!.vehicles);
      await _loadLastFixTimes(_fleet!.vehicles);
      _startWanwayDataRefreshTimer();
      _fleet!.setVehicleMovementHandler(_onMovement);
      _startEngineTimer();
      _loadGeofences();
    });
  }

void _startEngineTimer() {
    _engineTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      bool anyChanged = false;
      for (final k in _states.keys.toList()) {
        final s = _states[k]!;
        if (s.ignitionOn && s.isOnline) {
          _tickEngineHours(k);
          // Engine ON — parkedFor must be zero
          if (s.parkedFor > Duration.zero) {
            _states[k] = s.copyWith(parkedFor: Duration.zero);
          }
          anyChanged = true;
        } else if (!s.ignitionOn) {
          // Recalculate parkedFor from persisted timestamp every second
          final since = _loadPersistedParkedSince(k);
          if (since != null) {
            final realParked = DateTime.now().difference(since);
            final capped = realParked.inDays > 30 ? Duration.zero : realParked;
            // Only update if differs by more than 1s to avoid excess rebuilds
            if ((capped.inSeconds - s.parkedFor.inSeconds).abs() >= 1) {
              _states[k] = s.copyWith(parkedFor: capped);
              anyChanged = true;
            }
          }
        }
      }
      if (anyChanged) _driveTick.value = null;
    });
  }

  // ── Install date ──────────────────────────────────────────────────────────
  Future<void> _fetchAllInstallDates(List<VehicleModel> vehicles) async {
    for (final v in vehicles) {
      if (!_installDateFetched.contains(v.id)) _fetchInstallDate(v);
    }
  }

  Future<void> _fetchInstallDate(VehicleModel v) async {
    if (_installDateFetched.contains(v.id)) return;
    _installDateFetched.add(v.id);
    try {
      final raw        = await _fleet?.fetchDeviceInfo(v.id);
      final deviceInfo = raw is Map<String, dynamic> ? raw : null;
      if (deviceInfo != null) {
        final installTs = _firstStr(deviceInfo, const [
          'activationTime','registrationTime','installDate','install_date',
          'deviceRegistered','firstSeen','created_at','createdAt',
          'addTime','add_time','activateTime','activate_time',
        ]);
        if (installTs != null) {
          final parsed = _parseTimestamp(installTs);
          if (parsed != null) {
            _installDateCache[v.id] = parsed;
            if (_states.containsKey(v.id)) {
              _states[v.id] = _states[v.id]!.copyWith(installDate: parsed);
            }
            if (mounted) setState(() {});
          }
        }
      }
    } catch (e) { debugPrint('⚠️ Install date fetch error for ${v.id}: $e'); }
  }

  DateTime? _parseTimestamp(dynamic raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw.toLocal();
    if (raw is num) {
      final ms = raw.toInt();
      if (ms > 1000000000000) {
        final dt = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
        if (dt.year >= 2010 && dt.year <= 2030) return dt;
      }
      if (ms > 1000000000) {
        final dt = DateTime.fromMillisecondsSinceEpoch(ms * 1000, isUtc: true).toLocal();
        if (dt.year >= 2010 && dt.year <= 2030) return dt;
      }
      return null;
    }
    final str = raw.toString().trim();
    if (str.isEmpty) return null;
    final iso = DateTime.tryParse(str);
    if (iso != null) {
      final local = iso.toLocal();
      if (local.year >= 2010 && local.year <= 2030) return local;
    }
    final n = int.tryParse(str);
    if (n != null) {
      if (n > 1000000000000) {
        final dt = DateTime.fromMillisecondsSinceEpoch(n, isUtc: true).toLocal();
        if (dt.year >= 2010 && dt.year <= 2030) return dt;
      }
      if (n > 1000000000) {
        final dt = DateTime.fromMillisecondsSinceEpoch(n * 1000, isUtc: true).toLocal();
        if (dt.year >= 2010 && dt.year <= 2030) return dt;
      }
    }
    return null;
  }

  Future<void> _loadLastFixTimes(List<VehicleModel> vehicles) async {
    try {
      final dynamic summaries = await _callGetSummaries();
      if (summaries is Map) {
        for (final v in vehicles) {
          try {
            final dynamic summary = summaries[v.id];
            if (summary == null) continue;
            DateTime? lastFix;
            try { lastFix = summary.lastGpsTime  as DateTime?; } catch (_) {}
            try { lastFix ??= summary.lastSeenTime as DateTime?; } catch (_) {}
            try { lastFix ??= summary.lastUpdate   as DateTime?; } catch (_) {}
            if (lastFix != null) {
              _lastFixTimeCache[v.id] = lastFix;
              if (_states.containsKey(v.id)) {
                _states[v.id] = _states[v.id]!.copyWith(lastFixTime: lastFix);
              }
            }
          } catch (_) {}
        }
        if (mounted) setState(() {});
      }
    } catch (e) { debugPrint('⚠️ Last fix time load error: $e'); }
  }

  Future<dynamic> _callGetSummaries() async {
    try { return await (_persistentSync as dynamic).getAllVehicleSummaries(); }
    catch (_) { return null; }
  }

  // ── Wanway data fetch ─────────────────────────────────────────────────────
  Future<void> _fetchAllWanwayData(List<VehicleModel> vehicles) async {
    await Future.wait(vehicles.map(_fetchWanwayDataForVehicle));
  }

  Future<void> _fetchWanwayDataForVehicle(VehicleModel v) async {
    if (_wanwayFetchInFlight.contains(v.id)) return;
    _wanwayFetchInFlight.add(v.id);
    try {
      final today  = DateTime.now();
      final report = await _fleet?.fetchMileageReport(v.id, today);
      if (report != null) {
        bool updated = false;

        double todayKm = 0.0;
        try { todayKm = (report.todayDistanceKm as num?)?.toDouble() ?? 0.0; } catch (_) {}
        if (todayKm == 0.0) { try { todayKm = (report.dailyDistance as num?)?.toDouble() ?? 0.0; } catch (_) {} }
        if (todayKm == 0.0) { try { todayKm = (report.distanceToday as num?)?.toDouble() ?? 0.0; } catch (_) {} }

        double backendEngHrs = 0.0;
        try { backendEngHrs = (report.engineHours as num?)?.toDouble() ?? 0.0; } catch (_) {}
        if (backendEngHrs == 0.0) { try { backendEngHrs = (report.totalEngineHours as num?)?.toDouble() ?? 0.0; } catch (_) {} }
        if (backendEngHrs == 0.0) { try { backendEngHrs = (report.runningHours as num?)?.toDouble() ?? 0.0; } catch (_) {} }

        if (todayKm > 0) {
          _wanwayTodayKm[v.id] = todayKm;
          _reconcileTodayKm(v.id, todayKm);
          updated = true;
        }

        if (backendEngHrs > 0) {
          _wanwayEngineHours[v.id] = backendEngHrs;
          final backendSecs = (backendEngHrs * 3600).round();
          final localSecs   = _loadPersistedEngineSecs(v.id);
          if (backendSecs > localSecs) {
            _todayEngineSecsLocal[v.id] = backendSecs;
            _saveEngineSecs(v.id, backendSecs);
          }
          updated = true;
        }

        if (updated && _states.containsKey(v.id)) {
          final engineSecs = _todayEngineSecsLocal[v.id] ?? _loadPersistedEngineSecs(v.id);
          _states[v.id] = _states[v.id]!.copyWith(
            todayDistanceKm:      (_todayKmLocal[v.id] ?? 0) > 0 ? _todayKmLocal[v.id] : null,
            todayEngineSeconds:   engineSecs,
            todayDistFromBackend: todayKm > 0,
          );
          if (mounted) setState(() {});
        }
      }
    } catch (e) { debugPrint('⚠️ Wanway data fetch error for ${v.id}: $e'); }
    finally { _wanwayFetchInFlight.remove(v.id); }
  }

  void _startWanwayDataRefreshTimer() {
    _wanwayDataTimer?.cancel();
    _wanwayDataTimer = Timer.periodic(
      const Duration(milliseconds: _kWanwayDataRefreshMs), (_) {
        if (!mounted || _fleet == null) return;
        _fetchAllWanwayData(_fleet!.vehicles);
      });
  }

  Future<void> _hydrateColdStartData(List<VehicleModel> vehicles) async {
    if (_coldStartHydrated) return;
    _coldStartHydrated = true;
    try {
      final dynamic summaries = await _callGetSummaries();
      if (summaries is! Map) return;
      bool anyUpdated = false;
      for (final v in vehicles) {
        try {
          final dynamic summary = summaries[v.id];
          if (summary == null) continue;
          final existing = _states[v.id];
          if (existing == null) continue;

          double? todayDist;
          try { todayDist = (summary.todayDistanceKm as num?)?.toDouble(); } catch (_) {}

          final persistedSecs = _loadPersistedEngineSecs(v.id);
          _todayEngineSecsLocal[v.id] = persistedSecs;

          final localToday = _todayKmLocal[v.id] ?? 0.0;
          final adoptToday = (todayDist ?? 0) > localToday ? todayDist : null;
          if (adoptToday != null) {
            _todayKmLocal[v.id] = adoptToday;
            _saveTodayKm(v.id, adoptToday);
          }

          final needsToday = existing.todayDistanceKm == 0.0 &&
              !existing.todayDistFromBackend &&
              ((_todayKmLocal[v.id] ?? 0) > 0);

          if (needsToday || persistedSecs > 0) {
            _states[v.id] = existing.copyWith(
              todayDistanceKm:    needsToday ? _todayKmLocal[v.id] : null,
              todayEngineSeconds: persistedSecs > 0 ? persistedSecs : null,
            );
            anyUpdated = true;
          }
        } catch (_) {}
      }
      if (anyUpdated && mounted) setState(() {});
    } catch (e) { debugPrint('⚠️ Cold start hydration error: $e'); }
  }

  void _startGlowAnimation() {
    _glowTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!mounted) return;
      _rebuildGlowCircles();
    });
  }

  void _rebuildGlowCircles() {
    if (_activeId == null) return;
    final s = _states[_activeId!];
    if (s == null || !s.isMoving) {
      if (_glowCircles.isNotEmpty) setState(() => _glowCircles = {});
      return;
    }
    final pos   = s.smoothPos;
    final color = vehicleTypeColor(
      _fleet?.vehicles.cast<VehicleModel?>()
          .firstWhere((v) => v?.id == _activeId, orElse: () => null)
          ?.vehicleTypeKey ?? 'car',
    );
    final pulse = _glowCtrl.value;
    setState(() {
      _glowCircles = {
        Circle(
            circleId:    const CircleId('glow_outer'),
            center:      pos,
            radius:      28 + 14 * pulse,
            fillColor:   color.withOpacity(0.08 + 0.06 * pulse),
            strokeColor: color.withOpacity(0.20 + 0.15 * pulse),
            strokeWidth: 1),
        Circle(
            circleId:    const CircleId('glow_inner'),
            center:      pos,
            radius:      14 + 6 * pulse,
            fillColor:   color.withOpacity(0.12 + 0.08 * pulse),
            strokeColor: color.withOpacity(0.35 + 0.20 * pulse),
            strokeWidth: 2),
      };
    });
  }

  Future<void> _preloadBaseIcons() async {
    const types    = ['car','truck','bike','auto','bus','van','ambulance','tractor'];
    const statuses = ['moving','idle','offline'];
    const actives  = [false, true];
    for (final type in types) {
      final color = vehicleTypeColor(type);
      for (final active in actives) {
        for (final status in statuses) {
          final key = _IconKey(type, active, status, 0);
          if (!_iconCache.containsKey(key)) {
            _building.add(key);
            final desc = await _PngMapIcon.build(
                type: type, bodyColor: color, active: active,
                statusKey: status, headingDeg: 0);
            _iconCache[key] = desc;
            _building.remove(key);
          }
        }
      }
    }
    _startPinIcon ??= await _drawStartPin();
    if (!mounted) return;
    _markerCache.clear(); _markersDirty = true; _markerSnap = null;
    setState(() {});
  }

  BitmapDescriptor _iconFor(String type, bool active, String status, double heading) {
    final bucket = (((heading % 360) / 5).round() * 5) % 360;
    final key    = _IconKey(type, active, status, bucket);
    if (_iconCache.containsKey(key)) return _iconCache[key]!;
    final baseKey = _IconKey(type, active, status, 0);
    final base    = _iconCache[baseKey] ?? BitmapDescriptor.defaultMarker;
    if (!_building.contains(key)) {
      _building.add(key);
      _PngMapIcon.build(
        type: type, bodyColor: vehicleTypeColor(type),
        active: active, statusKey: status, headingDeg: bucket.toDouble(),
      ).then((desc) {
        if (!mounted) return;
        _iconCache[key] = desc;
        _building.remove(key);
        _markerCache.removeWhere((id, _) => _states[id] != null);
        _markersDirty = true; _markerSnap = null;
        setState(() {});
      });
    }
    return base;
  }

  Future<BitmapDescriptor> _drawStartPin() async {
    const sz = 48.0; const cx = sz / 2;
    final rec    = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.drawCircle(Offset(cx, cx), sz * 0.46,
        Paint()
          ..color      = _startColor.withOpacity(0.30)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));
    canvas.drawCircle(Offset(cx, cx), sz * 0.37, Paint()..color = _startColor);
    canvas.drawCircle(Offset(cx, cx), sz * 0.37,
        Paint()
          ..color     = Colors.white.withOpacity(0.30)
          ..style     = PaintingStyle.stroke
          ..strokeWidth = 2);
    canvas.drawCircle(Offset(cx, cx), sz * 0.15,
        Paint()..color = Colors.white.withOpacity(0.90));
    final img   = await rec.endRecording().toImage(sz.toInt(), sz.toInt());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return BitmapDescriptor.fromBytes(bytes!.buffer.asUint8List());
  }

  // ── Ticker (CHANGE-5) ─────────────────────────────────────────────────────
  void _onTick(Duration _) {
    if (_roadInterps.isEmpty) return;
    final dead = <String>[]; bool anyAlive = false;
    for (final e in _roadInterps.entries) {
      final s = _states[e.key];
      if (s == null || !s.isMoving) { dead.add(e.key); continue; }
      final alive = e.value.tick();
      final m = _markerCache[e.key];
      if (m != null) {
        _markerCache[e.key] = m.copyWith(positionParam: e.value.currentPos);
      }
      if (!alive) dead.add(e.key); else anyAlive = true;
    }
    for (final k in dead) _roadInterps.remove(k);
    if (mounted && anyAlive) setState(() => _markerSnap = _markerCache.values.toSet());
  }

  // ── Geocode ───────────────────────────────────────────────────────────────
  Future<void> _updateLiveAddress(String vehicleId, double lat, double lng) async {
    if (lat == 0.0 || lng == 0.0) return;

    final currentPos = LatLng(lat, lng);
    final lastPos    = _lastGeocodedPos[vehicleId];
    if (lastPos != null &&
        _RoadSnapService._distM(lastPos, currentPos) < _kGeocodeMinDistM) return;

    final cacheKey =
        '$vehicleId|${lat.toStringAsFixed(5)}|${lng.toStringAsFixed(5)}';

    if (_geocodeCache.containsKey(cacheKey)) {
      final cached     = _geocodeCache[cacheKey]!;
      final currentLive = _fleet?.vehicles.cast<VehicleModel?>()
          .firstWhere((v) => v?.id == vehicleId, orElse: () => null)
          ?.liveAddress;
      if (currentLive != cached) {
        _fleet?.updateVehicleLiveAddress(vehicleId, cached);
        if (mounted) setState(() {});
      }
      return;
    }

    if (_geocodeInFlight.contains(vehicleId)) return;
    _geocodeInFlight.add(vehicleId);
    try {
      final uri  = Uri.parse(
          'https://nominatim.openstreetmap.org/reverse?lat=$lat&lon=$lng&format=json&zoom=18&addressdetails=1');
      final resp = await http.get(uri, headers: {
        'User-Agent':      'NVIQFleetTracker/3.1 (live-tracking)',
        'Accept-Language': 'en',
      }).timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return;
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      String address = '';
      if (body.containsKey('address')) {
        final a               = body['address'] as Map<String, dynamic>;
        final building        = a['building']         as String?;
        final amenity         = a['amenity']          as String?;
        final residential     = a['residential']      as String?;
        final shop            = a['shop']             as String?;
        final office          = a['office']           as String?;
        final houseNumber     = a['house_number']     as String?;
        final road            = a['road']             as String?;
        final footway         = a['footway']          as String?;
        final path            = a['path']             as String?;
        final street          = a['street']           as String?;
        final suburb          = a['suburb']           as String? ??
            a['neighbourhood']     as String? ??
            a['quarter']           as String? ??
            a['allotments']        as String?;
        final residentialArea = a['residential_area'] as String?;
        final village         = a['village']          as String?;
        final townshipOrArea  = a['locality']         as String? ??
            a['hamlet']            as String? ??
            a['isolated_dwelling'] as String?;
        final cityDistrict    = a['city_district']    as String?;
        final city            = a['city']             as String? ??
            a['town']              as String? ??
            a['county']            as String?;
        final state           = a['state']            as String?;
        final region          = a['region']           as String?;
        final postcode        = a['postcode']         as String?;

        final parts = <String>[];
        if (building != null && building.isNotEmpty)           parts.add(building);
        else if (amenity != null && amenity.isNotEmpty)        parts.add(amenity);
        else if (shop != null && shop.isNotEmpty)              parts.add(shop);
        else if (office != null && office.isNotEmpty)          parts.add(office);
        else if (residential != null && residential.isNotEmpty) parts.add(residential);

        if (houseNumber != null && houseNumber.isNotEmpty) {
          if (road != null && road.isNotEmpty)          parts.add('$houseNumber $road');
          else if (street != null && street.isNotEmpty) parts.add('$houseNumber $street');
          else if (footway != null && footway.isNotEmpty) parts.add('$houseNumber $footway');
          else if (path != null && path.isNotEmpty)     parts.add('$houseNumber $path');
          else                                          parts.add(houseNumber);
        } else {
          if (road != null && road.isNotEmpty)          parts.add(road);
          else if (street != null && street.isNotEmpty) parts.add(street);
          else if (footway != null && footway.isNotEmpty) parts.add(footway);
          else if (path != null && path.isNotEmpty)     parts.add(path);
        }

        if (residentialArea != null && residentialArea.isNotEmpty &&
            !parts.contains(residentialArea)) parts.add(residentialArea);
        if (suburb != null && suburb.isNotEmpty && !parts.contains(suburb))
          parts.add(suburb);
        if (village != null && village.isNotEmpty && !parts.contains(village))
          parts.add(village);
        if (townshipOrArea != null && townshipOrArea.isNotEmpty &&
            !parts.contains(townshipOrArea)) parts.add(townshipOrArea);
        if (cityDistrict != null && cityDistrict.isNotEmpty &&
            cityDistrict != city && !parts.contains(cityDistrict))
          parts.add(cityDistrict);
        if (city != null && city.isNotEmpty && !parts.contains(city))
          parts.add(city);
        if (state != null && state.isNotEmpty && !parts.contains(state))
          parts.add(state);
        else if (region != null && region.isNotEmpty && !parts.contains(region))
          parts.add(region);
        if (postcode != null && postcode.isNotEmpty) parts.add(postcode);

        if (parts.isNotEmpty) address = parts.join(', ');
      }
      if (address.isEmpty && body.containsKey('display_name')) {
        address = (body['display_name'] as String)
            .split(',').take(10).map((s) => s.trim()).join(', ');
      }
      if (address.isEmpty) return;
      _geocodeCache[cacheKey]     = address;
      _geocodeCachePos[cacheKey]  = currentPos;
      _lastGeocodedPos[vehicleId] = currentPos;
      _fleet?.updateVehicleLiveAddress(vehicleId, address);
      if (mounted) setState(() {});
    } catch (_) {
    } finally { _geocodeInFlight.remove(vehicleId); }
  }

  String _getDisplayAddress(VehicleModel v) {
    final live = v.liveAddress;
    if (live != null && live.trim().isNotEmpty && live != 'Unknown location') return live;
    final fls = v.formattedLocationStr;
    if (fls  != null && fls.trim().isNotEmpty  && !_isCoordString(fls)  && fls  != 'Unknown location') return fls;
    final loc = v.location;
    if (loc  != null && loc.trim().isNotEmpty  && !_isCoordString(loc)  && loc  != 'Unknown location') return loc;
    final lklAddr = v.lastKnownLocation?.address;
    if (lklAddr != null && lklAddr.trim().isNotEmpty && !_isCoordString(lklAddr) &&
        lklAddr != 'Unknown location') return lklAddr;
    return 'Fetching location…';
  }

  static bool _isCoordString(String s) =>
      RegExp(r'^-?\d+\.\d+\s*,\s*-?\d+\.\d+$').hasMatch(s.trim());

  // ── Geofence ──────────────────────────────────────────────────────────────
  void _loadGeofences() {
    _geofences = _fleet?.geofences ?? [];
    if (mounted) setState(() {});
  }

  Set<Circle> get _geofenceCircles {
    final circles = <Circle>{};
    for (final f in _geofences) {
      if (f.type == GeofenceType.circle || f.radius != null) {
        circles.add(Circle(
          circleId:    CircleId('geo_${f.id}'),
          center:      LatLng(f.centerLat ?? 0, f.centerLng ?? 0),
          radius:      f.radius ?? 200,
          fillColor:   _geofenceColor.withOpacity(0.12),
          strokeColor: _geofenceColor.withOpacity(0.55),
          strokeWidth: 2,
        ));
      }
    }
    return circles;
  }

  Set<Polygon> get _geofencePolygons {
    final polys = <Polygon>{};
    for (final f in _geofences) {
      if (f.type == GeofenceType.polygon && (f.polygonPoints?.isNotEmpty ?? false)) {
        polys.add(Polygon(
          polygonId:   PolygonId('geop_${f.id}'),
          points:      f.polygonPoints!.map((p) => LatLng(p.latitude, p.longitude)).toList(),
          fillColor:   _accentPurple.withOpacity(0.12),
          strokeColor: _accentPurple.withOpacity(0.70),
          strokeWidth: 2,
        ));
      }
    }
    return polys;
  }

  void _checkGeofences(String vehicleId, LatLng pos) {
    for (final fence in _geofences) {
      if (fence.vehicleId != vehicleId && fence.vehicleId != 'all') continue;
      if (fence.status != GeofenceStatus.active) continue;
      final inside    = fence.isVehicleInside(pos.latitude, pos.longitude);
      final wasInside = _geofenceInside['${fence.id}_$vehicleId'] ?? false;
      if (inside != wasInside) {
        _geofenceInside['${fence.id}_$vehicleId'] = inside;
        final event       = inside ? 'ENTERED' : 'EXITED';
        final shouldAlert = fence.alertType == GeofenceAlertType.both ||
            (inside  && fence.alertType == GeofenceAlertType.entry) ||
            (!inside && fence.alertType == GeofenceAlertType.exit);
        if (shouldAlert) {
          _showGeofenceAlert(fence, event, vehicleId);
          _fleet?.updateGeofenceStatus(fence.id, GeofenceStatus.triggered);
          final idx = _geofences.indexWhere((f) => f.id == fence.id);
          if (idx >= 0) {
            _geofences[idx] = fence.copyWith(
                status: GeofenceStatus.triggered, triggeredAt: DateTime.now());
          }
        }
      }
    }
  }

  void _showGeofenceAlert(GeofenceModel fence, String event, String vehicleId) {
    final vehicle = _fleet?.vehicles.cast<VehicleModel?>()
        .firstWhere((v) => v?.id == vehicleId, orElse: () => null);
    final vName   = vehicle?.displayName ?? vehicleId;
    final isEntry = event == 'ENTERED';

    _showSnack(
      '🔔 Geofence: $vName ${isEntry ? "entered" : "exited"} "${fence.name}"',
      duration: const Duration(seconds: 5),
      color:    isEntry ? _statusOrange : _statusRed,
    );

    final now = DateTime.now();
    final s   = _states[vehicleId];
    _fleet?.addAlert(AlertModel(
      id:          '${vehicleId}_${fence.id}_${isEntry ? "enter" : "exit"}_${now.millisecondsSinceEpoch}',
      vehicleId:   vehicleId,
      vehicleReg:  vehicle?.vehicleReg ?? '',
      vehicleName: vName,
      title:       isEntry ? 'Geofence Entered: ${fence.name}' : 'Geofence Exited: ${fence.name}',
      message:     '$vName ${isEntry ? "entered" : "exited"} the zone "${fence.name}".',
      type:        isEntry ? AlertType.geofenceEnter : AlertType.geofenceExit,
      priority:    isEntry ? AlertPriority.medium : AlertPriority.high,
      timestamp:   now,
      latitude:    s?.smoothPos.latitude,
      longitude:   s?.smoothPos.longitude,
      speed:       s?.speed ?? 0.0,
      pocName:     vehicle?.pocName,
      pocContact:  vehicle?.pocContact,
      vehicleType: vehicle?.vehicleTypeKey ?? 'car',
    ));
  }

  // ── Seed states ───────────────────────────────────────────────────────────
  void _seedStates(List<VehicleModel> vehicles) {
    bool anyNew = false;
    for (final v in vehicles) {
      if (_seededVehicleIds.contains(v.id)) continue;

      _validators[v.id] ??= _CoordValidator();
      _liveRecords[v.id] ??= [];

      final rawLat = _parseDouble(v.lat);
      final rawLng = _parseDouble(v.lng);
      if (rawLat == null || rawLng == null) continue;
      if (rawLat == 0.0 && rawLng == 0.0) continue;

      final corrected = _applyOffset(rawLat, rawLng);
      final valid     = _validators[v.id]!.validate(corrected.latitude, corrected.longitude);
      if (valid == null) continue;

      _kalman[v.id] = _KalmanLatLng();

      final seedAccuracy = (v.gpsAccuracy != null && v.gpsAccuracy! > 0)
          ? v.gpsAccuracy! : 20.0;
      final smoothed    = _kalman[v.id]!.update(valid, seedAccuracy);
      _lastKalmanPos[v.id] = smoothed;

      final gpsTime     = _extractGpsFixTime(v) ?? v.lastUpdate;
      final devTime     = DateTime.now();
     final ignOn       = v.ignitionOn ?? (v.speed > 1.0);
      final spd         = v.speed;
      final installDate = _installDateCache[v.id] ?? gpsTime;

   // Load persisted park duration
      Duration seedParkedFor = Duration.zero;
      if (!ignOn) {
        final persistedSince = _loadPersistedParkedSince(v.id);
        if (persistedSince != null) {
          final elapsed = DateTime.now().difference(persistedSince);
          // Valid persisted timestamp found
          seedParkedFor = elapsed.inDays > 30 ? Duration.zero : elapsed;
        } else {
          // No persisted timestamp — use gpsTime as park start and save it
          // This handles cold start where car was already parked before app opened
          final sinceLastUpdate = DateTime.now().difference(gpsTime);
          if (sinceLastUpdate.inSeconds > 0 && sinceLastUpdate.inDays < 30) {
            seedParkedFor = sinceLastUpdate;
          }
          // Always save so future restarts use real timestamp
          _saveParkedSince(v.id, gpsTime);
        }
      } else {
        // Engine is ON — clear any stale park timestamp
        _saveParkedSince(v.id, null);
        seedParkedFor = Duration.zero;
      }
      final lastFixTime = _lastFixTimeCache[v.id] ?? gpsTime;

      final persistedTodayKm = _todayKmLocal[v.id] ?? _loadPersistedTodayKm(v.id);
      _todayKmLocal[v.id] = persistedTodayKm;

      final engineSecs = _todayEngineSecsLocal[v.id] ?? _loadPersistedEngineSecs(v.id);
      _todayEngineSecsLocal[v.id] = engineSecs;
     // Do NOT pre-set _prevIgnState here — let _onIgnitionChanged
      // handle it properly on first movement update.
      // Only set lastIgnOnTime if engine is currently ON.
      if (ignOn) {
        _prevIgnState[v.id] = true;
        _lastIgnOnTime[v.id] = DateTime.now();
      }
      // If ignOff, leave _prevIgnState unset so _onIgnitionChanged
      // properly fires and saves park timestamp on first poll.
      VehicleStatus initStatus;
      if (!v.isOnline)    initStatus = VehicleStatus.parked;
      else if (spd > 1.0) initStatus = VehicleStatus.moving;
      else if (ignOn)     initStatus = VehicleStatus.idle;
      else                initStatus = VehicleStatus.parked;

    _states[v.id] = _VState(
        position:             valid,
        smoothPos:            smoothed,
        heading:              v.heading,
        speed:                spd,
        status:               initStatus,
        isOnline:             v.isOnline,
        lastSeen:             gpsTime,
        installDate:          installDate,
        lastFixTime:          lastFixTime,
        batteryVoltage:       v.batteryVoltage ?? 0.0,
        ignitionOn:           ignOn,
        todayDistanceKm:      persistedTodayKm,
        todayEngineSeconds:   engineSecs,
        todayDistFromBackend: _wanwayTodayKm.containsKey(v.id),
        parkedFor:            seedParkedFor,
      );

      _trails[v.id] = [smoothed];
      _liveRecords[v.id]!.add(_PositionRecord(
        position: smoothed, speed: spd, heading: v.heading,
        gpsTime: gpsTime, deviceTime: devTime,
      ));

      _snapAndUpdateState(v.id, smoothed, smoothed);
      _updateLiveAddress(v.id, valid.latitude, valid.longitude);

      _seededVehicleIds.add(v.id);
      anyNew = true;
    }
    if (anyNew) {
      _markersDirty = true;
      _markerSnap   = null;
    }
  }

  DateTime? _extractGpsFixTime(VehicleModel v) {
    final candidates = <DateTime?>[];
    final now = DateTime.now();

    try { candidates.add(v.gpsTime       as DateTime?); } catch (_) {}
    try { candidates.add(v.gpsFixTime    as DateTime?); } catch (_) {}
    try { candidates.add(v.fixTime       as DateTime?); } catch (_) {}
    try { candidates.add(v.lastGpsUpdate as DateTime?); } catch (_) {}
    try { candidates.add(v.lastFixTime   as DateTime?); } catch (_) {}

    final rawFields = <dynamic>[];
    try { rawFields.add(v.gpsTimeStr); } catch (_) {}
    try { rawFields.add(v.rawGpsTime); } catch (_) {}
    try { rawFields.add(v.deviceTime); } catch (_) {}
    try { rawFields.add((v as dynamic).gpsTimeMs); } catch (_) {}

    for (final raw in rawFields) {
      if (raw != null) candidates.add(_parseTimestamp(raw));
    }

    DateTime? best;
    for (final dt in candidates) {
      if (dt == null) continue;
      if (dt.isAfter(now.add(const Duration(minutes: 5)))) continue;
      if (dt.year < 2010) continue;
      if (best == null || dt.isAfter(best)) best = dt;
    }
    return best;
  }

  void _snapAndUpdateState(String vehicleId, LatLng kalmanPos, LatLng fallback) {
    _RoadSnapService.instance.snapPoint(
      vehicleId: vehicleId,
      raw:       kalmanPos,
      fallback:  fallback,
    ).then((snapped) {
      if (!mounted) return;
      final existing = _states[vehicleId];
      if (existing == null) return;
      if (_RoadSnapService._distM(existing.smoothPos, snapped) < 1.0) return;
      _states[vehicleId] = existing.copyWith(smoothPos: snapped);
      _markerCache.remove(vehicleId);
      _markersDirty = true; _markerSnap = null;
      setState(() {});
    });
  }

  // ── CHANGE-5: Road path + interpolation via FREE OSRM ────────────────────
  void _buildRoadPathAndStartInterp({
    required String vehicleId,
    required LatLng fromPos,
    required LatLng toKalmanPos,
    required double fromHeading,
    required double toHeading,
  }) {
    final straightPath = [fromPos, toKalmanPos];
    final ex = _roadInterps[vehicleId];
    if (ex != null) {
      ex.retarget(newRoadPath: straightPath, newToHeading: toHeading);
    } else {
      _roadInterps[vehicleId] = _RoadInterpolator(
        roadPath:    straightPath,
        fromHeading: fromHeading,
        toHeading:   toHeading,
        startMs:     DateTime.now().millisecondsSinceEpoch,
        durationMs:  _kPollMs,
      );
    }

    _updateTrail(vehicleId, toKalmanPos, _states[vehicleId]?.speed ?? 0.0);
    if (vehicleId == _activeId) {
      _rebuildPolylines(vehicleId, _states[vehicleId]?.isMoving ?? false);
    }

    _markerCache.remove(vehicleId);
    _markersDirty = true; _markerSnap = null;
    if (mounted) setState(() {});

    // ── OSRM-3: Always call OSRM (free, no key check needed) ─────────────
    _RoadSnapService.instance.buildRoadPath(
      vehicleId: vehicleId,
      from:      fromPos,
      to:        toKalmanPos,
    ).then((roadPath) {
      if (!mounted) return;
      if (roadPath.length < 2) return;
      final interp   = _roadInterps[vehicleId];
      if (interp == null) return;
      final elapsed = DateTime.now().millisecondsSinceEpoch - interp.startMs;
      if (elapsed < _kPollMs * 0.85) {
        interp.retarget(newRoadPath: roadPath, newToHeading: toHeading);
      }
      // Also update the visible trail with road-snapped points
      if (vehicleId == _activeId) {
        _updateTrailWithRoadPath(vehicleId, roadPath);
        _rebuildPolylines(vehicleId, _states[vehicleId]?.isMoving ?? false);
        if (mounted) setState(() {});
      }
    });
  }

  // ── Update trail using road-snapped path segments ─────────────────────────
  void _updateTrailWithRoadPath(String vehicleId, List<LatLng> roadPath) {
    if (roadPath.length < 2) return;
    final trail = _trails[vehicleId] ??= [];
    // Replace the last segment with road-following points
    if (trail.isNotEmpty) {
      // Remove the last straight-line point we added
      if (trail.length > 1) trail.removeLast();
      // Add all road-snapped points
      for (final pt in roadPath.skip(1)) {
        if (trail.isEmpty || _RoadSnapService._distM(trail.last, pt) >= _kMinTrailDistM) {
          trail.add(pt);
        }
      }
    } else {
      trail.addAll(roadPath);
    }
    if (trail.length > _kMaxTrailPts) {
      trail.removeRange(0, trail.length - _kMaxTrailPts);
    }
  }

  // ── Movement handler ──────────────────────────────────────────────────────
  void _onMovement(Map<String, dynamic> data) {
    if (!mounted) return;

    final id = _firstStr(data, const [
      'id','vehicleId','vehicle_id','imei','IMEI','deviceId','device_id','unit_id'
    ]);
    if (id == null || id.isEmpty) return;

    var rawLat = _firstDouble(data, const [
      'lat','latitude','Lat','LAT','LATITUDE','gpsLat','gps_lat','y','northing'
    ]);
    var rawLng = _firstDouble(data, const [
      'lng','lon','longitude','Lng','LNG','LON','LONGITUDE','gpsLng','gps_lng','x','easting'
    ]);

    if (rawLat == null || rawLng == null) {
      for (final key in ['location','gps','position']) {
        if (data[key] is Map) {
          final sub = data[key] as Map<String, dynamic>;
          rawLat ??= _firstDouble(sub, const ['lat','latitude','y']);
          rawLng ??= _firstDouble(sub, const ['lng','lon','longitude','x']);
        }
      }
    }
    if (rawLat == null || rawLng == null) return;
    if (rawLat == 0.0 && rawLng == 0.0) return;

    final corrected = _applyOffset(rawLat, rawLng);
    _validators[id] ??= _CoordValidator();
    final validPos = _validators[id]!.validate(corrected.latitude, corrected.longitude);
    if (validPos == null) return;

    final speed      = _firstDouble(data, const ['speed','Speed','SPEED','spd','velocity']) ?? 0.0;
    final serverHead = _firstDouble(data, const ['heading','direction','course','angle','bearing']) ?? 0.0;
    final battery    = _firstDouble(data, const [
      'battery','voltage','bat','Voltage','volt','bat_v','external_voltage'
    ]) ?? 0.0;

    final (ignitionRaw, ignFound) = _parseIgnition(data);
    final bool ignition;
    if (ignFound) {
      ignition = ignitionRaw;
    } else {
      final prev = _states[id];
      ignition = speed > 1.0 ? true : (prev?.ignitionOn ?? false);
    }
    // gpsFixTime resolved below — will call _onIgnitionChanged after

    // GPS fix time
    DateTime gpsFixTime = DateTime.now();
    final gpsTimestampRaw    = _firstStr(data, const [
      'gpsTime','gps_time','gps_timestamp','fix_time','fixTime',
      'gpsFixTime','gps_fix_time','locationTime','location_time',
      'positionTime','position_time','deviceGpsTime','device_gps_time',
    ]);
    final deviceTimestampRaw = _firstStr(data, const ['deviceTime','device_time','dt']);
    final serverTimestampRaw = _firstStr(data, const [
      'timestamp','time','datetime','serverTime','server_time',
      'receiveTime','receive_time','lastUpdate','last_update',
    ]);
    final gpsTimeNumeric = data['gpsTime'] ?? data['gps_time'] ?? data['fix_time'];

    final now = DateTime.now();
    DateTime? parsed;

    if (parsed == null && gpsTimeNumeric is num) {
      parsed = _parseTimestamp(gpsTimeNumeric);
      if (parsed != null && parsed.isAfter(now.add(const Duration(minutes: 5)))) parsed = null;
    }
    if (parsed == null && gpsTimestampRaw != null) {
      parsed = _parseTimestamp(gpsTimestampRaw);
      if (parsed != null && parsed.isAfter(now.add(const Duration(minutes: 5)))) parsed = null;
    }
    if (parsed == null && deviceTimestampRaw != null) {
      parsed = _parseTimestamp(deviceTimestampRaw);
      if (parsed != null && parsed.isAfter(now.add(const Duration(minutes: 5)))) parsed = null;
    }
    if (parsed == null && serverTimestampRaw != null) {
      parsed = _parseTimestamp(serverTimestampRaw);
      if (parsed != null && parsed.isAfter(now.add(const Duration(minutes: 5)))) parsed = null;
    }
    if (parsed != null) gpsFixTime = parsed;
   final lastFixTime = gpsFixTime;
    _onIgnitionChanged(id, ignition, eventTime: gpsFixTime);

    final prev = _states[id];
    _kalman[id] ??= _KalmanLatLng();
    final smoothed     = _kalman[id]!.update(validPos, 20.0);
    _headCalc[id] ??= _HeadingCalc();
    final computedHead = _headCalc[id]!.update(validPos, serverHead);
    final heading      = (speed > 1.0 && serverHead < 1.0) ? computedHead : serverHead;

    // Distance accounting
    final serverToday = _firstDouble(data, const [
      'todayDistance','todayKm','today_km','today_dist','dailyDistance',
      'daily_km','distance_today','mileage_today',
    ]);

    double newDist = prev?.distanceKm ?? 0.0;
    if (prev != null && speed > 1.0) {
      final deltaKm = _haversineKm(prev.smoothPos, smoothed);
      final deltaM  = deltaKm * 1000.0;
      if (deltaM >= _kMinTrailDistM && deltaM <= 500.0) {
        newDist += deltaKm;
        _addTodayKmDelta(id, deltaKm);
      }
    }

    if (serverToday != null && serverToday > 0) {
      _reconcileTodayKm(id, serverToday);
    }

    final newToday = _todayKmLocal[id] ?? _loadPersistedTodayKm(id);
    final newMax   = speed > (prev?.maxSpeedKmh ?? 0.0) ? speed : prev?.maxSpeedKmh ?? 0.0;

  int stops = prev?.stopCount ?? 0;
    if ((prev?.isMoving ?? false) && speed <= 1) stops++;

   Duration parkedFor;
    if (!ignition) {
      final persistedSince = _loadPersistedParkedSince(id);
      if (persistedSince != null) {
        // Use real timestamp — accurate even after app restart
        final elapsed = DateTime.now().difference(persistedSince);
        parkedFor = elapsed.inDays > 30 ? Duration.zero : elapsed;
      } else {
        // No saved timestamp yet — save one now using gpsFixTime
        // This means the car parked at or before the last GPS fix
        _saveParkedSince(id, gpsFixTime);
        final elapsed = DateTime.now().difference(gpsFixTime);
        parkedFor = (elapsed.inDays > 30 || elapsed.inSeconds < 0)
            ? Duration.zero
            : elapsed;
      }
    } else {
      // Ignition ON — clear park timestamp
      final existingSince = _loadPersistedParkedSince(id);
      if (existingSince != null) _saveParkedSince(id, null);
      parkedFor = Duration.zero;
    }

    VehicleStatus st;
    final stStr = _firstStr(data, const ['status','Status','vehicleStatus'])?.toLowerCase() ?? '';
    if      (stStr == 'static' || stStr == 'parked' || stStr == 'stopped') st = VehicleStatus.parked;
    else if (stStr == 'moving' || stStr == 'online')                        st = VehicleStatus.moving;
    else if (stStr == 'idle')                                               st = VehicleStatus.idle;
    else if (stStr.isNotEmpty) {
      st = VehicleStatus.values.firstWhere(
          (e) => e.name.toLowerCase() == stStr,
          orElse: () => _deriveStatus(speed, ignition));
    } else {
      st = _deriveStatus(speed, ignition);
    }

    final existingInstallDate = _installDateCache[id] ?? prev?.installDate;
    _lastFixTimeCache[id] = lastFixTime;
    final currentEngineSecs = _todayEngineSecsLocal[id] ?? _loadPersistedEngineSecs(id);

    final newState = (prev ?? _VState(
      position: validPos, smoothPos: smoothed, heading: heading,
      speed: speed, status: st, isOnline: true, lastSeen: gpsFixTime,
    )).copyWith(
      position:             validPos,
      smoothPos:            smoothed,
      heading:              heading,
      speed:                speed,
      status:               st,
      isOnline:             true,
      lastSeen:             gpsFixTime,
      installDate:          existingInstallDate,
      lastFixTime:          lastFixTime,
      distanceKm:           newDist,
      todayDistanceKm:      newToday,
      todayDistFromBackend: (_wanwayTodayKm[id] ?? 0) > 0,
      maxSpeedKmh:          newMax,
      stopCount:            stops,
      batteryVoltage:       battery > 0 ? battery : prev?.batteryVoltage ?? 0.0,
      ignitionOn:           ignition,
      ignitionRawReceived:  ignFound,
      parkedFor:            parkedFor,
      todayEngineSeconds:   currentEngineSecs,
    );
    _states[id] = newState;
    _seededVehicleIds.add(id);

    _liveRecords[id] ??= [];
    _liveRecords[id]!.add(_PositionRecord(
      position: smoothed, speed: speed, heading: heading,
      gpsTime: gpsFixTime, deviceTime: lastFixTime,
    ));
    if (_liveRecords[id]!.length > 10000) {
      _liveRecords[id]!.removeRange(0, _liveRecords[id]!.length - 10000);
    }

    final prevKalman = _lastKalmanPos[id];
    _lastKalmanPos[id] = smoothed;

    if (st == VehicleStatus.moving && prevKalman != null &&
        _RoadSnapService._distM(prevKalman, smoothed) >= _kRoadsSnapMinDistM) {
      _buildRoadPathAndStartInterp(
        vehicleId:   id,
        fromPos:     prev?.smoothPos ?? smoothed,
        toKalmanPos: smoothed,
        fromHeading: prev?.heading ?? heading,
        toHeading:   heading,
      );
    } else if (st != VehicleStatus.moving) {
      _snapAndUpdateState(id, smoothed, smoothed);
      _roadInterps.remove(id);
    } else {
      _snapAndUpdateState(id, smoothed, smoothed);
    }

    if (id == _activeId && _followCam) {
      _smoothFollowCamera(smoothed, heading);
    }

    if (_markerCache.containsKey(id)) {
      final interpPos = (st == VehicleStatus.moving)
          ? (_roadInterps[id]?.currentPos ?? smoothed)
          : smoothed;
      _markerCache[id] = _markerCache[id]!.copyWith(positionParam: interpPos);
    }
    _markersDirty = true;

    _fleet?.updateVehicleAnalytics(
      vehicleId: id, speed: speed, distanceKm: newDist,
      todayKm: newToday, totalKm: 0,
      satellites: 0, accuracy: 0,
    );

    _tryRecordGPSFix(
      id: id, validPos: validPos, speed: speed, heading: heading,
      battery: battery, ignition: ignition,
      gpsFixTime: gpsFixTime, lastFixTime: lastFixTime,
      newToday: newToday,
    );

    _checkGeofences(id, smoothed);
    _updateLiveAddress(id, validPos.latitude, validPos.longitude);

    if (mounted) setState(() {});
  }

  void _tryRecordGPSFix({
    required String id, required LatLng validPos,
    required double speed, required double heading,
    required double battery, required bool ignition,
    required DateTime gpsFixTime, required DateTime lastFixTime,
    required double newToday,
  }) {
    try {
      final vehicleForAddress = _fleet?.vehicles.cast<VehicleModel?>()
          .firstWhere((v) => v?.id == id, orElse: () => null);
      if (vehicleForAddress == null) return;
      (_persistentSync as dynamic).recordGPSFixWithOdometer(
        vehicleId: id, latitude: validPos.latitude, longitude: validPos.longitude,
        speed: speed, heading: heading, accuracy: 0, satellites: 0,
        batteryVoltage: battery, ignitionOn: ignition, gpsTime: gpsFixTime,
        deviceTime: lastFixTime, address: _getDisplayAddress(vehicleForAddress),
        serverOdometerKm: null, todayDistance: newToday, source: 'wanway',
      );
    } catch (_) {}
  }

  VehicleStatus _deriveStatus(double speed, bool ignitionOn) {
    if (speed > 1.0) return VehicleStatus.moving;
    if (ignitionOn)  return VehicleStatus.idle;
    return VehicleStatus.parked;
  }

  // ── Field helpers ─────────────────────────────────────────────────────────
  static double? _firstDouble(Map<String, dynamic> data, List<String> keys) {
    for (final k in keys) {
      final v = data[k]; if (v == null) continue;
      if (v is num) return v.toDouble();
      final p = double.tryParse(v.toString().trim());
      if (p != null) return p;
    }
    return null;
  }

  static int? _firstInt(Map<String, dynamic> data, List<String> keys) {
    for (final k in keys) {
      final v = data[k]; if (v == null) continue;
      if (v is int)  return v;
      if (v is num)  return v.toInt();
      return int.tryParse(v.toString().trim());
    }
    return null;
  }

  static String? _firstStr(Map<String, dynamic> data, List<String> keys) {
    for (final k in keys) {
      final v = data[k];
      if (v != null && v.toString().isNotEmpty) return v.toString();
    }
    return null;
  }

  static double? _parseDouble(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString().trim());
  }

  // ── Trail ─────────────────────────────────────────────────────────────────
  void _updateTrail(String id, LatLng snappedPos, double speed) {
    final trail = _trails[id] ??= [];
    if (trail.isNotEmpty &&
        _RoadSnapService._distM(trail.last, snappedPos) < _kMinTrailDistM) return;
    trail.add(snappedPos);
    if (trail.length > _kMaxTrailPts) trail.removeRange(0, trail.length - _kMaxTrailPts);
    if (trail.length == 1 && _startPinIcon != null) {
      _startPins[id] = _makeStartPin(id, trail.first);
    }
  }

  Marker _makeStartPin(String id, LatLng pos) => Marker(
    markerId:   MarkerId('start_$id'),
    position:   pos,
    icon:       _startPinIcon!,
    anchor:     const Offset(0.5, 0.5),
    flat:       true,
    zIndex:     2.0,
    infoWindow: const InfoWindow(title: 'Journey Start'),
  );

  void _rebuildPolylines(String id, bool isMoving) {
    final trail = _trails[id];
    if (trail == null || trail.length < 2) return;
    _polylines = {
      Polyline(
          polylineId: const PolylineId('trail_glow'),
          points:     trail,
          color:      _routeColor.withOpacity(0.18),
          width:      10,
          startCap:   Cap.roundCap,
          endCap:     Cap.roundCap,
          jointType:  JointType.round),
      Polyline(
          polylineId: const PolylineId('trail_main'),
          points:     trail,
          color:      _routeColor.withOpacity(isMoving ? 0.85 : 0.45),
          width:      4,
          startCap:   Cap.roundCap,
          endCap:     Cap.roundCap,
          jointType:  JointType.round,
          patterns:   isMoving
              ? []
              : [PatternItem.dash(12), PatternItem.gap(6)]),
    };
  }

  // ── Camera ────────────────────────────────────────────────────────────────
  void _smoothFollowCamera(LatLng target, double bearing) {
    _camTimer?.cancel();
    _camTimer = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || !_followCam) return;
      _mapCtrl?.animateCamera(CameraUpdate.newCameraPosition(
          CameraPosition(
              target:  target,
              zoom:    17.0,
              tilt:    55.0,
              bearing: bearing)));
    });
  }

  Future<void> _initCamera() async {
    if (!mounted || !_mapReady) return;

    if (_activeId != null) {
      final s = _states[_activeId!];
      if (s != null) {
        final pos = s.smoothPos;
        if (pos.latitude != 0.0 || pos.longitude != 0.0) {
          _mapCtrl?.animateCamera(CameraUpdate.newCameraPosition(
              CameraPosition(target: pos, zoom: 16.5, tilt: 55, bearing: s.heading)));
          return;
        }
      }
    }

    for (final vid in _states.keys) {
      final s = _states[vid];
      if (s != null && (s.smoothPos.latitude != 0.0 || s.smoothPos.longitude != 0.0)) {
        _mapCtrl?.animateCamera(CameraUpdate.newCameraPosition(
            CameraPosition(target: s.smoothPos, zoom: 15.0, tilt: 30)));
        return;
      }
    }

    if (_fleet?.vehicles.isNotEmpty ?? false) {
      _centerAll(_fleet!.vehicles);
    } else {
      _mapCtrl?.animateCamera(CameraUpdate.newCameraPosition(
          const CameraPosition(target: _kFallbackCenter, zoom: _kFallbackZoom)));
    }
  }

  Set<Circle> get _allCircles => {..._glowCircles, ..._geofenceCircles};

  // ── Markers ───────────────────────────────────────────────────────────────
  String _statusKey(_VState? s) {
    if (s == null || !s.isOnline) return 'offline';
    if (s.isMoving) return 'moving';
    if (s.isIdle)   return 'idle';
    return 'offline';
  }

  String _statusLabel(_VState? s) {
    if (s == null)   return 'IDLE';
    if (!s.isOnline) return 'OFFLINE';
    if (s.isMoving)  return 'MOVING';
    if (s.isIdle)    return 'IDLE';
    return s.isOnline ? 'STATIC' : 'PARKED';
  }

  Set<Marker> _getMarkers(List<VehicleModel> vehicles) {
    if (!_markersDirty && _markerSnap != null) return _markerSnap!;
    for (final v in vehicles) {
      final s     = _states[v.id];
      final isAct = v.id == _activeId;

      LatLng? pos;
      if (s != null) {
        final interpPos = _roadInterps[v.id]?.currentPos;
        pos = (s.isMoving && interpPos != null) ? interpPos : s.smoothPos;
      }

      if (pos == null) {
        final rawLat = _parseDouble(v.lat);
        final rawLng = _parseDouble(v.lng);
        if (rawLat != null && rawLng != null && !(rawLat == 0.0 && rawLng == 0.0)) {
          final corrected = _applyOffset(rawLat, rawLng);
          _validators[v.id] ??= _CoordValidator();
          pos = _validators[v.id]!.validate(corrected.latitude, corrected.longitude);
        }
      }
      if (pos == null) continue;
      if (pos.latitude == 0.0 && pos.longitude == 0.0) continue;

      final heading = (s?.isMoving == true && _roadInterps[v.id] != null)
          ? _roadInterps[v.id]!.currentHeading
          : (s?.heading ?? v.heading);

      final status = _statusKey(s);
      final icon   = _iconFor(v.vehicleTypeKey, isAct, status, heading);
      _markerCache[v.id] = Marker(
        markerId:   MarkerId(v.id),
        position:   pos,
        rotation:   0,
        icon:       icon,
        anchor:     const Offset(0.5, 0.5),
        flat:       true,
        zIndex:     isAct ? 3.0 : 1.0,
        onTap:      () => _selectVehicle(v),
        infoWindow: InfoWindow(
          title:   v.displayName,
          snippet: '${(s?.speed ?? v.speed).toStringAsFixed(0)} km/h · ${_statusLabel(s)}',
        ),
      );
    }
    _markersDirty = false;
    _markerSnap   = {..._markerCache.values, ..._startPins.values};
    return _markerSnap!;
  }

  void _applyCurrentStyle() {
    if (_mapCtrl == null) return;
    _mapCtrl!.setMapStyle(_kMapStyles[_mapStyleIdx].jsonStyle);
  }

  // ── Navigation ────────────────────────────────────────────────────────────
  void _navigateToDashboard() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const DashboardScreen()),
      (route) => false,
    );
  }

  void _openPlaybackScreen(VehicleModel v) {
    Navigator.push(context, MaterialPageRoute(
      builder: (_) => PlaybackScreen(
        vehicleId:        v.id,
        vehicleName:      v.displayName,
        vehicleType:      v.vehicleTypeKey,
        liveRecords:      List<_PositionRecord>.from(_liveRecords[v.id] ?? []),
        fetchTripHistory: (id, date) => _fleet!.fetchTripHistory(id, date),
        darkMode:         _isDark,
      ),
    ));
  }

  // ── Theme helpers ─────────────────────────────────────────────────────────
  bool get _isDark {
    try { return context.read<AppSettingsProvider>().darkMode; } catch (_) { return true; }
  }

  Color get _bg          => _isDark ? _bgDark      : _bgLight;
  Color get _card        => _isDark ? _cardDark    : _cardLight;
  Color get _cardM       => _isDark ? _cardMid     : _cardMidLight;
  Color get _textPrimary => _isDark ? Colors.white                   : _textDark;
  Color get _textSub     => _isDark ? const Color(0xffe8f0ff)        : Colors.black87;
  Color get _textMuted   => _isDark ? const Color(0xffc0d4ff)        : Colors.black54;
  Color get _border      => _isDark ? Colors.white.withOpacity(0.18) : Colors.black.withOpacity(0.12);
  Color get _topBarBg    => _isDark ? Colors.white.withOpacity(0.09) : Colors.white.withOpacity(0.95);

  // ═══════════════════════════════════════════════════════════════════════════
  // BUILD — identical to v3.0, isRoadSnapped now always true
  // ═══════════════════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    return Consumer<FleetProvider>(builder: (_, fleet, __) {
      final vehicles = fleet.vehicles;
      if (fleet.geofences != _geofences) _geofences = fleet.geofences;
      if (vehicles.isEmpty) return _buildConnecting();

      if (_activeId == null || !vehicles.any((v) => v.id == _activeId)) {
        _activeId = vehicles.first.id;
      }
      final active  = vehicles.firstWhere((v) => v.id == _activeId, orElse: () => vehicles.first);
      final activeS = _states[active.id];

      LatLng initPos; double initZoom, initTilt;
      if (activeS != null &&
          (activeS.smoothPos.latitude != 0.0 || activeS.smoothPos.longitude != 0.0)) {
        initPos  = activeS.smoothPos; initZoom = 16.5; initTilt = 55;
      } else {
        final rawLat = _parseDouble(active.lat);
        final rawLng = _parseDouble(active.lng);
        if (rawLat != null && rawLng != null && !(rawLat == 0.0 && rawLng == 0.0)) {
          final corrected = _applyOffset(rawLat, rawLng);
          _validators[active.id] ??= _CoordValidator();
          final valid = _validators[active.id]!.validate(corrected.latitude, corrected.longitude);
          initPos  = valid ?? _kFallbackCenter;
          initZoom = valid != null ? 15.0 : _kFallbackZoom;
          initTilt = valid != null ? 30.0 : 0;
        } else {
          initPos = _kFallbackCenter; initZoom = _kFallbackZoom; initTilt = 0;
        }
      }

      return WillPopScope(
        onWillPop: () async { _navigateToDashboard(); return false; },
        child: Scaffold(
          backgroundColor: _bg,
          body: Stack(children: [
            Positioned.fill(child: GoogleMap(
              initialCameraPosition: CameraPosition(
                  target:  initPos,
                  zoom:    initZoom,
                  tilt:    initTilt,
                  bearing: activeS?.heading ?? 0),
              onMapCreated: (c) {
                _mapCtrl  = c;
                _mapReady = true;
                Future.delayed(const Duration(milliseconds: 300), () {
                  if (mounted) _applyCurrentStyle();
                  Future.delayed(const Duration(milliseconds: 600), () {
                    if (mounted) _initCamera();
                  });
                });
              },
              markers:                 _getMarkers(vehicles),
              polylines:               _polylines,
              polygons:                _geofencePolygons,
              circles:                 _allCircles,
              myLocationEnabled:       true,
              myLocationButtonEnabled: false,
              zoomControlsEnabled:     false,
              mapToolbarEnabled:       false,
              compassEnabled:          true,
              trafficEnabled:          _trafficEnabled,
              rotateGesturesEnabled:   true,
              tiltGesturesEnabled:     true,
              mapType:                 _kMapStyles[_mapStyleIdx].mapType,
              onCameraMoveStarted: () {
                if (_followCam) setState(() => _followCam = false);
              },
            )),
            Positioned(
              top: 0, left: 0, right: 0, height: 160,
              child: IgnorePointer(child: Container(decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter, end: Alignment.bottomCenter,
                  colors: [_bg.withOpacity(0.92), Colors.transparent]))))),
            _buildTopBar(fleet, vehicles),
            _buildMapControls(),
            _buildSpeedHud(activeS),
            _buildFollowBtn(active),
            if (_showStylePicker) _buildStylePicker(),
            _buildFleetStats(vehicles),
            if (_sidebarOpen) _buildVehicleList(vehicles),
            _buildBottomPanel(active, activeS),
          ]),
        ),
      );
    });
  }

  // ── Top bar ───────────────────────────────────────────────────────────────
  Widget _buildTopBar(FleetProvider fleet, List<VehicleModel> vehicles) {
    final movingCount = _states.values.where((s) => s.isMoving).length;

    // Build the inner content widget first, then wrap with Positioned + animate
    final Widget topBarContent = SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
        child: Row(
          children: [
            _glassBtn(Icons.arrow_back_ios_new_rounded, _navigateToDashboard),
            const SizedBox(width: 8),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color:        _topBarBg,
                  borderRadius: BorderRadius.circular(16),
                  border:       Border.all(color: _border),
                ),
                child: Row(
                  children: [
                    ShaderMask(
                      shaderCallback: (r) => const LinearGradient(
                          colors: [_accentBlue, _accentPurple]).createShader(r),
                      child: const Icon(Icons.location_on_rounded,
                          color: Colors.white, size: 16),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'NVIQ Live Tracking',
                            style: GoogleFonts.rajdhani(
                              color:       _textPrimary,
                              fontSize:    14,
                              fontWeight:  FontWeight.w700,
                              letterSpacing: 0.5,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Row(
                            children: [
                              AnimatedBuilder(
                                animation: _pulseCtrl,
                                builder: (_, __) => Container(
                                  width:  5,
                                  height: 5,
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
                                  '$movingCount moving · ${vehicles.length} total',
                                  style: GoogleFonts.rajdhani(
                                    color:      _statusGreen,
                                    fontSize:   10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            GestureDetector(
              onTap: () => setState(() => _sidebarOpen = !_sidebarOpen),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _sidebarOpen
                      ? _accentBlue.withOpacity(0.25)
                      : _topBarBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _sidebarOpen
                        ? _accentBlue.withOpacity(0.60)
                        : _border,
                  ),
                ),
                child: Icon(
                  Icons.directions_car_rounded,
                  color: _sidebarOpen ? _accentBlue : _textPrimary,
                  size: 18,
                ),
              ),
            ),
            const SizedBox(width: 6),
            _glassBtn(Icons.center_focus_strong_rounded, () {
              setState(() {
                _followCam  = false;
                _sidebarOpen = false;
              });
              _centerAll(vehicles);
            }),
            const SizedBox(width: 6),
            _glassBtn(Icons.my_location_rounded, () async {
              try {
                final p = await LocationService().getCurrentPosition();
                if (!mounted) return;
                _mapCtrl?.animateCamera(CameraUpdate.newCameraPosition(
                    CameraPosition(
                        target: LatLng(p.lat, p.lng),
                        zoom:   17.0,
                        tilt:   30.0)));
              } catch (_) {}
            }),
            const SizedBox(width: 6),
            Stack(
              clipBehavior: Clip.none,
              children: [
                _glassBtn(
                  Icons.notifications_active_rounded,
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const AlertsScreen()),
                  ),
                ),
                Builder(builder: (_) {
                  final count = fleet.unreadAlertCount;
                  if (count <= 0) return const SizedBox.shrink();
                  return Positioned(
                    right: -3,
                    top:   -3,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                            colors: [_statusRed, Color(0xffff7043)]),
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '$count',
                        style: const TextStyle(
                          color:      Colors.white,
                          fontSize:   9,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ],
        ),
      ),
    );

    return Positioned(
      top: 0, left: 0, right: 0,
      child: topBarContent
          .animate()
          .fadeIn(duration: 400.ms)
          .slideY(begin: -0.2, end: 0),
    );
  }

  Widget _glassBtn(IconData icon, VoidCallback onTap) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color:        _topBarBg,
        borderRadius: BorderRadius.circular(14),
        border:       Border.all(color: _border),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.25), blurRadius: 8)]),
      child: Icon(icon, color: _textPrimary, size: 18)),
  );

  Widget _buildMapControls() {
    return Positioned(
      left: 12, top: 115,
      child: Column(children: [
        GestureDetector(
          onTap: () => setState(() {
            _showStylePicker = !_showStylePicker;
            if (_sidebarOpen) _sidebarOpen = false;
          }),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              gradient: _showStylePicker
                  ? const LinearGradient(colors: [_accentBlue, _accentPurple])
                  : null,
              color:        _showStylePicker ? null : _card.withOpacity(0.97),
              borderRadius: BorderRadius.circular(12),
              border:       Border.all(
                  color: _showStylePicker ? Colors.transparent : _border),
              boxShadow: _showStylePicker
                  ? [BoxShadow(color: _accentBlue.withOpacity(0.4), blurRadius: 12)]
                  : null),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(_kMapStyles[_mapStyleIdx].icon,
                  color: _showStylePicker ? Colors.white : _kMapStyles[_mapStyleIdx].accent,
                  size: 17),
              const SizedBox(height: 3),
              Text('MAP', style: TextStyle(
                  color: _showStylePicker ? Colors.white : _textSub,
                  fontSize: 8, fontWeight: FontWeight.w800, letterSpacing: 0.5)),
            ]))),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: () {
            final s = _activeId != null ? _states[_activeId!] : null;
            if (s != null) {
              _mapCtrl?.animateCamera(CameraUpdate.newCameraPosition(
                  CameraPosition(
                      target: s.smoothPos, zoom: 17, tilt: 0, bearing: 0)));
            }
          },
          child: Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
                color: _card.withOpacity(0.97),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _border)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.view_in_ar_rounded, color: Colors.white, size: 16),
              const SizedBox(height: 3),
              Text('TOP', style: TextStyle(
                  color: Colors.white, fontSize: 8,
                  fontWeight: FontWeight.w800, letterSpacing: 0.5)),
            ]))),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: () => setState(() => _trafficEnabled = !_trafficEnabled),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: _trafficEnabled
                  ? _statusGreen.withOpacity(0.20)
                  : _card.withOpacity(0.97),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: _trafficEnabled
                      ? _statusGreen.withOpacity(0.65)
                      : _border)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.traffic_rounded,
                  color: _trafficEnabled ? _statusGreen : Colors.white, size: 16),
              const SizedBox(height: 3),
              Text('TRF', style: TextStyle(
                  color: _trafficEnabled ? _statusGreen : Colors.white,
                  fontSize: 8, fontWeight: FontWeight.w800, letterSpacing: 0.5)),
            ]))),
      ]),
    ).animate().slideX(begin: -1, end: 0, duration: 500.ms, curve: Curves.easeOutCubic);
  }

  Widget _buildStylePicker() {
    return Positioned.fill(
      child: GestureDetector(
        onTap: () => setState(() => _showStylePicker = false),
        child: Container(
          color: Colors.black.withOpacity(0.55),
          child: Align(
            alignment: Alignment.topLeft,
            child: GestureDetector(
              onTap: () {},
              child: SafeArea(child: Container(
                margin:  const EdgeInsets.only(top: 112, left: 56),
                width:   220,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color:        _card,
                  borderRadius: BorderRadius.circular(20),
                  border:       Border.all(color: _border),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withOpacity(0.5), blurRadius: 30)]),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 4, 6, 10),
                    child: Row(children: [
                      const Icon(Icons.palette_rounded, color: _accentBlue, size: 14),
                      const SizedBox(width: 6),
                      Text('MAP STYLE', style: GoogleFonts.rajdhani(
                          color: _textPrimary, fontSize: 11,
                          fontWeight: FontWeight.w800, letterSpacing: 1.5)),
                    ])),
                  ...List.generate(_kMapStyles.length, (i) {
                    final style = _kMapStyles[i];
                    final isSel = i == _mapStyleIdx;
                    return GestureDetector(
                      onTap: () {
                        setState(() {
                          _mapStyleIdx    = i;
                          _showStylePicker = false;
                          _markerCache.clear();
                          _markersDirty = true;
                          _markerSnap   = null;
                        });
                        _applyCurrentStyle();
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        margin:   const EdgeInsets.symmetric(vertical: 2),
                        padding:  const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                        decoration: BoxDecoration(
                          color:        isSel ? style.accent.withOpacity(0.22) : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                          border:       Border.all(
                              color: isSel ? style.accent.withOpacity(0.65) : Colors.transparent)),
                        child: Row(children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                                color:        style.accent.withOpacity(0.22),
                                borderRadius: BorderRadius.circular(8)),
                            child: Icon(style.icon, color: style.accent, size: 14)),
                          const SizedBox(width: 10),
                          Expanded(child: Text(style.label,
                              style: TextStyle(
                                  color: isSel ? style.accent : _textSub,
                                  fontSize: 12, fontWeight: FontWeight.w700))),
                          if (isSel) Icon(Icons.check_circle_rounded, color: style.accent, size: 14),
                        ])));
                  }),
                  const SizedBox(height: 4),
                  Container(height: 1, color: _border),
                  const SizedBox(height: 6),
                  GestureDetector(
                    onTap: () => setState(() => _trafficEnabled = !_trafficEnabled),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding:  const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                      decoration: BoxDecoration(
                        color:        _trafficEnabled
                            ? _statusGreen.withOpacity(0.20)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        border:       Border.all(
                            color: _trafficEnabled
                                ? _statusGreen.withOpacity(0.65)
                                : Colors.transparent)),
                      child: Row(children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                              color:        _statusGreen.withOpacity(0.22),
                              borderRadius: BorderRadius.circular(8)),
                          child: Icon(Icons.traffic_rounded,
                              color: _trafficEnabled ? _statusGreen : Colors.white,
                              size: 14)),
                        const SizedBox(width: 10),
                        Expanded(child: Text('Traffic Layer',
                            style: TextStyle(
                                color: _trafficEnabled ? _statusGreen : _textSub,
                                fontSize: 12, fontWeight: FontWeight.w700))),
                        if (_trafficEnabled)
                          const Icon(Icons.check_circle_rounded,
                              color: _statusGreen, size: 14),
                      ]))),
                ]),
              )),
            ),
          ),
        ),
      ),
    ).animate().fadeIn(duration: 200.ms)
        .scale(begin: const Offset(0.9, 0.9), end: const Offset(1, 1));
  }

  Widget _buildConnecting() => Scaffold(
    backgroundColor: _bg,
    body: Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Container(
        width: 72, height: 72,
        decoration: BoxDecoration(
          gradient:     const RadialGradient(colors: [_accentBlue, _accentPurple]),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [BoxShadow(color: _accentBlue.withOpacity(0.35), blurRadius: 30)]),
        child: const Icon(Icons.location_on_rounded, color: Colors.white, size: 36),
      ).animate().scale(duration: 600.ms, curve: Curves.elasticOut),
      const SizedBox(height: 24),
      Text('Connecting to Fleet…',
          style: GoogleFonts.rajdhani(
              color: _textPrimary, fontSize: 20,
              fontWeight: FontWeight.w700, letterSpacing: 1.2)),
      const SizedBox(height: 8),
      Text('Establishing real-time link',
          style: GoogleFonts.rajdhani(color: _textMuted, fontSize: 14)),
      const SizedBox(height: 28),
      SizedBox(width: 200,
          child: LinearProgressIndicator(
              color: _accentBlue, backgroundColor: _border)),
    ])),
  );

  Widget _buildSpeedHud(_VState? s) {
    final spd      = s?.speed ?? 0.0;
    final isMoving = spd > 0;
    final color    = isMoving
        ? (spd > 80 ? _statusRed : spd > 40 ? _statusOrange : _statusGreen)
        : _textMuted;
    return Positioned(
      right: 12, top: 115,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color:        _card.withOpacity(0.98),
          borderRadius: BorderRadius.circular(18),
          border:       Border.all(color: color.withOpacity(0.55), width: 1.5),
          boxShadow: [
            BoxShadow(color: color.withOpacity(0.30), blurRadius: 18),
            BoxShadow(color: Colors.black.withOpacity(0.4), blurRadius: 8)]),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ShaderMask(
            shaderCallback: (r) => LinearGradient(
                colors: isMoving
                    ? [color, color.withOpacity(0.8)]
                    : [_textMuted, _textMuted.withOpacity(0.7)]).createShader(r),
            child: Text(spd.toStringAsFixed(0),
                style: GoogleFonts.orbitron(
                    color: Colors.white, fontSize: 32, fontWeight: FontWeight.w900))),
          Text('km/h', style: GoogleFonts.rajdhani(
              color: _textSub, fontSize: 11, letterSpacing: 1, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          AnimatedBuilder(animation: _pulseCtrl, builder: (_, __) => Container(
            width: 8, height: 8,
            decoration: BoxDecoration(
              color:  color.withOpacity(isMoving ? 0.5 + 0.5 * _pulseCtrl.value : 0.4),
              shape:  BoxShape.circle,
              boxShadow: isMoving
                  ? [BoxShadow(color: color.withOpacity(0.5), blurRadius: 8)]
                  : []))),
        ])),
    ).animate().slideX(begin: 1, end: 0, duration: 500.ms, curve: Curves.easeOutCubic);
  }

  Widget _buildFollowBtn(VehicleModel v) => Positioned(
    right: 12, bottom: 210,
    child: GestureDetector(
      onTap: () {
        setState(() => _followCam = !_followCam);
        if (_followCam) {
          final s = _states[v.id];
          if (s != null) _smoothFollowCamera(s.smoothPos, s.heading);
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 44, height: 44,
        decoration: BoxDecoration(
          color:        _followCam ? _accentBlue.withOpacity(0.28) : _card.withOpacity(0.97),
          borderRadius: BorderRadius.circular(14),
          border:       Border.all(
              color: _followCam ? _accentBlue.withOpacity(0.75) : _border),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.35), blurRadius: 10)]),
        child: Icon(
            _followCam ? Icons.navigation_rounded : Icons.navigation_outlined,
            color: _followCam ? _accentBlue : Colors.white, size: 20))));

  Widget _buildFleetStats(List<VehicleModel> vehicles) {
    final moving  = _states.values.where((s) => s.isMoving).length;
    final idle    = _states.values.where((s) => s.isIdle).length;
    final parked  = _states.values.where((s) => s.isParked).length;
    final offline = vehicles.where((v) => !v.isOnline).length;
    return Positioned(
      left: 12, bottom: 200,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color:        _card.withOpacity(0.98),
          borderRadius: BorderRadius.circular(16),
          border:       Border.all(color: _border),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.35), blurRadius: 20)]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('FLEET STATUS', style: GoogleFonts.rajdhani(
              color: _textPrimary, fontSize: 8,
              fontWeight: FontWeight.w800, letterSpacing: 1.5)),
          const SizedBox(height: 6),
          _sRow(Icons.speed_rounded,         'Moving',  '$moving',  _statusGreen),
          const SizedBox(height: 4),
          _sRow(Icons.pause_circle_rounded,  'Idle',    '$idle',    _statusOrange),
          const SizedBox(height: 4),
          _sRow(Icons.local_parking_rounded, 'Static',  '$parked',  _accentBlue),
          const SizedBox(height: 4),
          _sRow(Icons.wifi_off_rounded,      'Offline', '$offline', _textMuted),
        ])));
  }

  Widget _sRow(IconData icon, String label, String val, Color color) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: color, size: 12),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(
            color: _textSub, fontSize: 10, fontWeight: FontWeight.w600)),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
              color:        color.withOpacity(0.22),
              borderRadius: BorderRadius.circular(5)),
          child: Text(val, style: TextStyle(
              color: color, fontSize: 10, fontWeight: FontWeight.w900))),
      ]);

  Widget _buildVehicleList(List<VehicleModel> vehicles) {
    return Positioned.fill(
      child: GestureDetector(
        onTap: () => setState(() => _sidebarOpen = false),
        child: Container(
          color: Colors.black.withOpacity(0.55),
          child: Align(
            alignment: Alignment.topRight,
            child: GestureDetector(
              onTap: () {},
              child: SafeArea(
                child: Container(
                  margin: const EdgeInsets.only(top: 68, right: 12, bottom: 110),
                  width:  200,
                  decoration: BoxDecoration(
                    color:        _card,
                    borderRadius: BorderRadius.circular(20),
                    border:       Border.all(color: _border),
                    boxShadow: [
                      BoxShadow(color: Colors.black.withOpacity(0.4), blurRadius: 24)]),
                  child: Column(children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
                      child: Row(children: [
                        Text('Fleet (${vehicles.length})',
                            style: GoogleFonts.rajdhani(
                                color: _textPrimary, fontSize: 13,
                                fontWeight: FontWeight.w800)),
                        const Spacer(),
                        GestureDetector(
                          onTap: () => setState(() => _sidebarOpen = false),
                          child: const Icon(Icons.close_rounded,
                              color: Colors.white, size: 18)),
                      ])),
                    Container(height: 1, color: _border),
                    Expanded(
                      child: ListView.builder(
                        padding:     const EdgeInsets.symmetric(vertical: 6),
                        itemCount:   vehicles.length,
                        itemBuilder: (_, i) {
                          final v     = vehicles[i];
                          final isSel = v.id == _activeId;
                          final s     = _states[v.id];
                          final color = vehicleTypeColor(v.vehicleTypeKey);
                          return GestureDetector(
                            onTap: () {
                              _selectVehicle(v);
                              setState(() => _sidebarOpen = false);
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              margin:   const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              padding:  const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                              decoration: BoxDecoration(
                                color:        isSel ? color.withOpacity(0.18) : Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: isSel ? color.withOpacity(0.55) : Colors.transparent)),
                              child: Row(children: [
                                Container(
                                  width: 36, height: 36,
                                  decoration: BoxDecoration(
                                    color:        color.withOpacity(0.18),
                                    borderRadius: BorderRadius.circular(10),
                                    border:       Border.all(color: color.withOpacity(0.40))),
                                  child: Stack(children: [
                                    Center(child: VehicleImageWidget(
                                        type:     v.vehicleTypeKey,
                                        color:    color,
                                        size:     24,
                                        showGlow: false)),
                                    Positioned(right: 0, top: 0,
                                      child: AnimatedBuilder(
                                        animation: _pulseCtrl,
                                        builder:   (_, __) => Container(
                                          width: 7, height: 7,
                                          decoration: BoxDecoration(
                                            color: (s?.isOnline ?? v.isOnline)
                                                ? ((s?.isMoving ?? false)
                                                    ? _statusGreen.withOpacity(
                                                        0.6 + 0.4 * _pulseCtrl.value)
                                                    : _statusOrange.withOpacity(0.9))
                                                : Colors.white24,
                                            shape:  BoxShape.circle,
                                            border: Border.all(color: _card, width: 1.2))))),
                                  ])),
                                const SizedBox(width: 9),
                                Expanded(child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(v.displayName,
                                        style: TextStyle(
                                            color:      isSel ? color : _textPrimary,
                                            fontSize:   11,
                                            fontWeight: FontWeight.w800),
                                        maxLines: 1, overflow: TextOverflow.ellipsis),
                                    Text('${(s?.speed ?? v.speed).toStringAsFixed(0)} km/h',
                                        style: TextStyle(
                                            color:      _textSub,
                                            fontSize:   9,
                                            fontWeight: FontWeight.w600)),
                                  ])),
                                if (s?.isMoving ?? false)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 4, vertical: 2),
                                    decoration: BoxDecoration(
                                        color:        _statusGreen.withOpacity(0.20),
                                        borderRadius: BorderRadius.circular(5)),
                                    child: const Text('LIVE',
                                        style: TextStyle(
                                            color:      _statusGreen,
                                            fontSize:   8,
                                            fontWeight: FontWeight.w900))),
                              ])));
                        })),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // BOTTOM PANEL  — isRoadSnapped always true (OSRM always available)
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildBottomPanel(VehicleModel v, _VState? s) {
    final interp   = _roadInterps[v.id];
    final speed    = s?.speed ?? v.speed;
    final heading  = (s?.isMoving == true && interp != null)
        ? interp.currentHeading
        : (s?.heading ?? v.heading);
    final vColor   = vehicleTypeColor(v.vehicleTypeKey);
    final isMoving = s?.isMoving ?? false;
    final isOnline = s?.isOnline ?? v.isOnline;
    final ignOn    = s?.ignitionOn ?? false;
    final batt     = s?.batteryVoltage ?? 0.0;

    final todayKm     = _todayKmLocal[v.id] ?? (s?.todayDistanceKm ?? 0.0);
    final engineSecs  = s?.todayEngineSeconds ?? (_todayEngineSecsLocal[v.id] ?? 0);
    final engineHrs   = engineSecs / 3600.0;
    final maxSpd      = s?.maxSpeedKmh ?? 0.0;
    final stopCount   = s?.stopCount ?? 0;
    final parkedFor   = s?.parkedFor ?? Duration.zero;
    final liveCount   = _liveRecords[v.id]?.length ?? 0;

    final todayFromBackend = s?.todayDistFromBackend ?? _wanwayTodayKm.containsKey(v.id);
    final displayAddress   = _getDisplayAddress(v);

    final Color  statusColor;
    final String statusLabel;
    if (isMoving)       { statusColor = _statusGreen;  statusLabel = 'MOVING'; }
    else if (!isOnline) { statusColor = _statusRed;    statusLabel = 'OFFLINE'; }
    else if (ignOn)     { statusColor = _statusOrange; statusLabel = 'IDLE'; }
    else                { statusColor = _accentBlue;   statusLabel = 'STATIC'; }

    final batColor = batt >= 12.0
        ? _statusGreen
        : batt >= 10.0 ? _statusOrange : batt > 0 ? _statusRed : _textMuted;

    String engineHrsStr;
    if (engineSecs > 0) {
      final h      = engineSecs ~/ 3600;
      final m      = (engineSecs % 3600) ~/ 60;
      final secRem = engineSecs % 60;
      if (h > 0)      engineHrsStr = m > 0 ? '${h}h ${m}m' : '${h}h';
      else if (m > 0) engineHrsStr = '${m}m ${secRem}s';
      else            engineHrsStr = '${secRem}s';
    } else { engineHrsStr = '—'; }

    final todayKmStr = todayKm > 0 ? '${todayKm.toStringAsFixed(1)} km' : '—';
// Show ON ROAD only when vehicle is online AND has a confirmed OSRM snap
    final bool isRoadSnapped = isOnline &&
        _RoadSnapService.instance.hasSnap(v.id);
    final Widget panelWidget = GestureDetector(
      onVerticalDragEnd: (d) {
        final vel = d.primaryVelocity ?? 0;
        if (vel < -200) setState(() => _panelExpanded = true);
        if (vel >  200) setState(() => _panelExpanded = false);
      },
      child: AnimatedContainer(
        duration:    const Duration(milliseconds: 380),
        curve:       Curves.easeOutCubic,
        constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.72),
        decoration: BoxDecoration(
          color:        _card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border:       Border.all(color: vColor.withOpacity(0.20)),
          boxShadow: [
            BoxShadow(color: vColor.withOpacity(0.12), blurRadius: 30,
                offset: const Offset(0, -6)),
            BoxShadow(color: Colors.black.withOpacity(0.45), blurRadius: 20)]),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(height: 2,
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [
                Colors.transparent,
                vColor.withOpacity(0.9),
                _accentPurple.withOpacity(0.5),
                Colors.transparent]),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)))),
          GestureDetector(
            onTap: () => setState(() => _panelExpanded = !_panelExpanded),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 10, 0, 0),
              child: Center(child: Container(
                width: 36, height: 3,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [
                    vColor.withOpacity(0.6), vColor.withOpacity(0.25)]),
                  borderRadius: BorderRadius.circular(10)))))),

          // Vehicle header
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: _border))),
            child: Row(children: [
              Container(
                width: 40, height: 40,
                decoration: BoxDecoration(
                  color:        vColor.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(12),
                  border:       Border.all(color: vColor.withOpacity(0.45))),
                child: Center(child: VehicleImageWidget(
                    type: v.vehicleTypeKey, color: vColor, size: 26, showGlow: false))),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(v.displayName, style: GoogleFonts.rajdhani(
                    color: _textPrimary, fontSize: 15, fontWeight: FontWeight.w800),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Row(children: [
                  AnimatedBuilder(animation: _pulseCtrl, builder: (_, __) => Container(
                    width: 6, height: 6,
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(
                          isMoving ? 0.6 + 0.4 * _pulseCtrl.value : 1.0),
                      shape: BoxShape.circle))),
                  const SizedBox(width: 5),
                  Text(statusLabel, style: GoogleFonts.rajdhani(
                      color: statusColor, fontSize: 12, fontWeight: FontWeight.w900)),
                  const SizedBox(width: 8),
                  Text(_timeAgo(s?.lastSeen ?? v.lastUpdate),
                      style: GoogleFonts.rajdhani(
                          color: _textSub, fontSize: 10, fontWeight: FontWeight.w600)),
                  // OSRM-5: "ON ROAD" badge always visible
                if (isRoadSnapped) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color:        _statusGreen.withOpacity(0.18),
                        borderRadius: BorderRadius.circular(4),
                        border:       Border.all(color: _statusGreen.withOpacity(0.45))),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.alt_route_rounded,
                            color: _statusGreen, size: 8),
                        const SizedBox(width: 2),
                        Text('ON ROAD', style: GoogleFonts.rajdhani(
                            color: _statusGreen, fontSize: 7,
                            fontWeight: FontWeight.w900)),
                      ])),
                  ],
                ]),
              ])),
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color:        (ignOn ? _statusGreen : _statusRed).withOpacity(0.18),
                  borderRadius: BorderRadius.circular(8),
                  border:       Border.all(
                      color: (ignOn ? _statusGreen : _statusRed).withOpacity(0.55))),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  AnimatedBuilder(animation: _pulseCtrl, builder: (_, __) => Container(
                    width: 5, height: 5,
                    decoration: BoxDecoration(shape: BoxShape.circle,
                        color: (ignOn ? _statusGreen : _statusRed).withOpacity(
                            ignOn ? 0.5 + 0.5 * _pulseCtrl.value : 1.0)))),
                  const SizedBox(width: 4),
                  Text(ignOn ? 'ENGINE ON' : 'ENGINE OFF',
                      style: GoogleFonts.rajdhani(
                          color: ignOn ? _statusGreen : _statusRed,
                          fontSize: 9, fontWeight: FontWeight.w900)),
                ])),
            ])),

          if (_panelExpanded)
            Flexible(
              child: SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: SafeArea(
                  top: false,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    _infoRow(
                      _infoCell(Icons.today_rounded, _accentPurple,
                          'Today Distance', todayKmStr,
                          todayFromBackend ? '24HR DATA' : 'SESSION'),
                      _infoCell(Icons.bolt_rounded,
                          ignOn ? _statusGreen : _statusRed,
                          'Ignition',
                          ignOn
                              ? 'ON'
                              : 'OFF${parkedFor.inSeconds > 60 ? " (${_fmtParked(parkedFor)})" : ""}',
                          ignOn ? 'ENGINE ON' : 'ENGINE OFF',
                          warn: !ignOn && isOnline)),
                    _rowDiv(),
                    _infoRow(
                      _infoCell(Icons.battery_charging_full_rounded, batColor,
                          'Battery',
                          batt > 0 ? '${batt.toStringAsFixed(1)} V' : '—', null),
                      _infoCell(Icons.timer_rounded,
                          engineSecs > 0 ? _statusGreen : _textMuted,
                          'Today Run Time', engineHrsStr,
                          engineSecs > 3600
                              ? '${engineHrs.toStringAsFixed(1)} hrs'
                              : 'LIVE')),
                    _rowDiv(),
                    _infoRow(
                      _infoCell(Icons.crop_free_rounded, _geofenceColor,
                          'Geofences',
                          '${_geofences.where((f) => f.vehicleId == v.id || f.vehicleId == "all").length} active',
                          null),
                      _infoCell(Icons.speed_rounded,
                          maxSpd > 100 ? _statusRed : _accentPurple,
                          'Max Speed Today',
                          maxSpd > 0 ? '${maxSpd.toStringAsFixed(0)} km/h' : '—',
                          'PEAK')),
                    _rowDiv(),
                    _infoRow(
                      _infoCell(Icons.stop_circle_rounded, _statusOrange,
                          'Stops Today',
                          stopCount > 0 ? '$stopCount stops' : '0 stops', null),
                      _infoCell(Icons.local_parking_rounded,
                          parkedFor.inMinutes > 0 ? _accentBlue : _textMuted,
                          'Parked For',
                          parkedFor.inSeconds > 0 ? _fmtParked(parkedFor) : '—',
                          null)),
                    _rowDiv(),

                    // Address row
                    GestureDetector(
                      onTap: () {
                        final pos = s?.smoothPos;
                        if (pos != null) _openMaps(pos.latitude, pos.longitude);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                            border: Border(bottom: BorderSide(color: _border))),
                        child: Row(children: [
                          const Icon(Icons.location_on_rounded,
                              color: Colors.white, size: 14),
                          const SizedBox(width: 8),
                          Expanded(child: Text(displayAddress,
                              style: GoogleFonts.rajdhani(
                                  color: _textSub, fontSize: 11,
                                  fontWeight: FontWeight.w700),
                              maxLines: 2, overflow: TextOverflow.ellipsis)),
                          const SizedBox(width: 6),
                          Container(width: 24, height: 24,
                              decoration: BoxDecoration(
                                  color:        _cardM,
                                  borderRadius: BorderRadius.circular(7)),
                              child: const Icon(Icons.chevron_right_rounded,
                                  color: Colors.white, size: 16)),
                        ]))),

                    // Speed / Heading bar
                    Container(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                      decoration: BoxDecoration(
                          border: Border(bottom: BorderSide(color: _border))),
                      child: Row(children: [
                        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('CURRENT SPEED', style: GoogleFonts.rajdhani(
                              color: _textSub, fontSize: 8,
                              fontWeight: FontWeight.w800, letterSpacing: 1)),
                          const SizedBox(height: 2),
                          Row(crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Text(speed.toStringAsFixed(0),
                                    style: GoogleFonts.orbitron(
                                        color: isMoving ? _statusGreen : _statusOrange,
                                        fontSize: 26, fontWeight: FontWeight.w900)),
                                const SizedBox(width: 4),
                                Text('km/h', style: GoogleFonts.rajdhani(
                                    color: _textSub, fontSize: 11,
                                    fontWeight: FontWeight.w800)),
                              ]),
                        ]),
                        const Spacer(),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text('HEADING', style: GoogleFonts.rajdhani(
                              color: _textSub, fontSize: 8,
                              fontWeight: FontWeight.w800, letterSpacing: 1)),
                          const SizedBox(height: 2),
                          Row(children: [
                            Text(_compassLabel(heading),
                                style: GoogleFonts.orbitron(
                                    color: vColor, fontSize: 16,
                                    fontWeight: FontWeight.w700)),
                            const SizedBox(width: 3),
                            Text('${heading.toStringAsFixed(0)}°',
                                style: GoogleFonts.rajdhani(
                                    color: _textSub, fontSize: 11,
                                    fontWeight: FontWeight.w700)),
                          ]),
                        ]),
                        const SizedBox(width: 18),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text('IGNITION', style: GoogleFonts.rajdhani(
                              color: _textSub, fontSize: 8,
                              fontWeight: FontWeight.w800, letterSpacing: 1)),
                          const SizedBox(height: 2),
                          AnimatedBuilder(animation: _pulseCtrl, builder: (_, __) => Container(
                            width: 16, height: 16,
                            decoration: BoxDecoration(
                              color:  ignOn
                                  ? _statusGreen.withOpacity(0.3 + 0.2 * _pulseCtrl.value)
                                  : _statusRed.withOpacity(0.25),
                              shape: BoxShape.circle,
                              border: Border.all(
                                  color: ignOn ? _statusGreen : _statusRed,
                                  width: 2),
                              boxShadow: ignOn
                                  ? [BoxShadow(
                                      color:     _statusGreen.withOpacity(
                                          0.4 + 0.3 * _pulseCtrl.value),
                                      blurRadius: 8)]
                                  : null))),
                        ]),
                      ])),

                    // Action buttons
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                      child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                        _actionBtn(Icons.history_rounded, _accentPurple, 'History',
                            () => Navigator.push(context, MaterialPageRoute(
                                builder: (_) => TripHistoryScreen(vehicleId: v.id)))),
                        _playbackActionBtn(v, liveCount),
                        _actionBtnHighlight(
                          Icons.crop_free_rounded,
                          LinearGradient(colors: [
                            _geofenceColor.withOpacity(0.85),
                            _accentPurple.withOpacity(0.85)]),
                          Colors.white, 'Geofence',
                          () => _openCreativeGeofenceSheet(v),
                          badge: _geofences.where((f) =>
                              f.vehicleId == v.id || f.vehicleId == 'all').isNotEmpty
                              ? '${_geofences.where((f) => (f.vehicleId == v.id || f.vehicleId == "all") && f.status == GeofenceStatus.active).length}'
                              : null),
                        _actionBtn(Icons.terminal_rounded, _statusOrange,
                            'Commands', () => _showCommandSheet(v)),
                        _actionBtn(Icons.insert_drive_file_rounded, _accentBlue,
                            'Report', () => Navigator.push(context, MaterialPageRoute(
                                builder: (_) => TripHistoryScreen(vehicleId: v.id)))),
                      ])),

                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                      child: Row(children: [
                        GestureDetector(
                          onTap: () => setState(() => _showStylePicker = true),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color:        _kMapStyles[_mapStyleIdx].accent.withOpacity(0.18),
                              borderRadius: BorderRadius.circular(10),
                              border:       Border.all(
                                  color: _kMapStyles[_mapStyleIdx].accent.withOpacity(0.50))),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(_kMapStyles[_mapStyleIdx].icon,
                                  color: _kMapStyles[_mapStyleIdx].accent, size: 12),
                              const SizedBox(width: 5),
                              Text(_kMapStyles[_mapStyleIdx].label, style: TextStyle(
                                  color:      _kMapStyles[_mapStyleIdx].accent,
                                  fontSize:   10, fontWeight: FontWeight.w800)),
                              const SizedBox(width: 4),
                              Icon(Icons.expand_less_rounded,
                                  color: _kMapStyles[_mapStyleIdx].accent, size: 12),
                            ]))),
                        const Spacer(),
                        if (todayFromBackend)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color:        _statusGreen.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(7),
                              border:       Border.all(
                                  color: _statusGreen.withOpacity(0.45))),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              const Icon(Icons.cloud_done_rounded,
                                  color: _statusGreen, size: 10),
                              const SizedBox(width: 4),
                              Text('24HR DATA', style: GoogleFonts.rajdhani(
                                  color: _statusGreen, fontSize: 8,
                                  fontWeight: FontWeight.w800, letterSpacing: 0.5)),
                            ])),
                      ])),
                    const SizedBox(height: 8),
                  ]),
                ),
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(children: [
                VehicleImageWidget(
                    type: v.vehicleTypeKey, color: Colors.white,
                    size: 18, showGlow: false),
                const SizedBox(width: 7),
                Text('${speed.toStringAsFixed(0)} km/h',
                    style: GoogleFonts.rajdhani(
                        color: isMoving ? _statusGreen : _textSub,
                        fontSize: 13, fontWeight: FontWeight.w800)),
                const SizedBox(width: 10),
                AnimatedBuilder(animation: _pulseCtrl, builder: (_, __) => Container(
                  width: 8, height: 8,
                  decoration: BoxDecoration(
                    color: ignOn
                        ? _statusGreen.withOpacity(0.6 + 0.4 * _pulseCtrl.value)
                        : _statusRed.withOpacity(0.9),
                    shape: BoxShape.circle,
                    boxShadow: ignOn
                        ? [BoxShadow(color: _statusGreen.withOpacity(0.5), blurRadius: 6)]
                        : null))),
                const SizedBox(width: 4),
                Text(ignOn ? 'IGN ON' : 'IGN OFF',
                    style: GoogleFonts.rajdhani(
                        color: ignOn ? _statusGreen : _statusRed,
                        fontSize: 11, fontWeight: FontWeight.w800)),
                const SizedBox(width: 10),
                const Icon(Icons.route_rounded, color: Colors.white, size: 13),
                const SizedBox(width: 3),
                Text(todayKmStr, style: GoogleFonts.rajdhani(
                    color: _textSub, fontSize: 11, fontWeight: FontWeight.w700)),
                const Spacer(),
                GestureDetector(
                  onTap: () => setState(() => _panelExpanded = true),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [
                        vColor.withOpacity(0.40), vColor.withOpacity(0.18)]),
                      borderRadius: BorderRadius.circular(9),
                      border:       Border.all(color: vColor.withOpacity(0.55))),
                    child: Text('Details', style: GoogleFonts.rajdhani(
                        color: vColor, fontSize: 11, fontWeight: FontWeight.w800)))),
              ])),
            SafeArea(top: false, child: const SizedBox(height: 4)),
          ],
        ]),
      ),
    );

    return Positioned(
      bottom: 0, left: 0, right: 0,
      child: panelWidget
          .animate()
          .slideY(begin: 1, end: 0, duration: 600.ms, curve: Curves.easeOutCubic),
    );
  }

  Widget _playbackActionBtn(VehicleModel v, int liveCount) {
    final isMoving = _states[v.id]?.isMoving ?? false;
    final color    = isMoving ? _statusGreen : _statusGreen.withOpacity(0.7);
    return GestureDetector(
      onTap: () => _openPlaybackScreen(v),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Stack(clipBehavior: Clip.none, children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            width: 38, height: 38,
            decoration: BoxDecoration(
              color:  color.withOpacity(0.18),
              shape:  BoxShape.circle,
              border: Border.all(
                  color: color.withOpacity(isMoving ? 0.70 : 0.35),
                  width: isMoving ? 2.0 : 1.0),
              boxShadow: isMoving
                  ? [BoxShadow(color: color.withOpacity(0.40), blurRadius: 10)]
                  : null),
            child: Icon(Icons.play_circle_outline_rounded, color: color, size: 18)),
          if (isMoving)
            Positioned(right: -2, top: -2,
              child: AnimatedBuilder(animation: _pulseCtrl, builder: (_, __) => Container(
                width: 10, height: 10,
                decoration: BoxDecoration(
                  color:  _statusGreen.withOpacity(0.6 + 0.4 * _pulseCtrl.value),
                  shape:  BoxShape.circle,
                  border: Border.all(color: _card, width: 1.5),
                  boxShadow: [
                    BoxShadow(color: _statusGreen.withOpacity(0.5), blurRadius: 6)])))),
          if (liveCount > 0)
            Positioned(left: -3, top: -4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                    color:        _accentPurple,
                    borderRadius: BorderRadius.circular(5)),
                child: Text(liveCount > 999 ? '999+' : '$liveCount',
                    style: const TextStyle(
                        color: Colors.white, fontSize: 7,
                        fontWeight: FontWeight.w900)))),
        ]),
        const SizedBox(height: 4),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Text('Playback', style: GoogleFonts.rajdhani(
              color: _textSub, fontSize: 9, fontWeight: FontWeight.w700)),
          if (isMoving) ...[
            const SizedBox(width: 2),
            Container(width: 4, height: 4,
                decoration: const BoxDecoration(
                    color: _statusGreen, shape: BoxShape.circle))],
        ]),
      ]));
  }

  // ── Info cell helpers ─────────────────────────────────────────────────────
  Widget _infoRow(Widget left, Widget right) => Row(children: [
    Expanded(child: left),
    Container(width: 1, height: 62,
        decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter,
            colors: [Colors.transparent, _border, Colors.transparent]))),
    Expanded(child: right),
  ]);

  Widget _infoCell(IconData icon, Color color, String label, String value,
      String? badge, {bool warn = false}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(children: [
          AnimatedBuilder(animation: _pulseCtrl, builder: (_, __) => Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color:        color.withOpacity(
                  warn ? 0.15 + 0.08 * _pulseCtrl.value : 0.18),
              borderRadius: BorderRadius.circular(9),
              boxShadow: warn
                  ? [BoxShadow(color: color.withOpacity(0.22 + 0.15 * _pulseCtrl.value),
                      blurRadius: 6)]
                  : null),
            child: Icon(icon, color: color, size: 14))),
          const SizedBox(width: 9),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(
                color: _textSub, fontSize: 9,
                fontWeight: FontWeight.w700, letterSpacing: 0.3),
                maxLines: 1),
            const SizedBox(height: 3),
            Text(value, style: GoogleFonts.rajdhani(
                color: _isDark ? color : _textDark, fontSize: 13,
                fontWeight: FontWeight.w900),
                maxLines: 1, overflow: TextOverflow.ellipsis),
            if (badge != null) ...[
              const SizedBox(height: 2),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                    color:        color.withOpacity(0.20),
                    borderRadius: BorderRadius.circular(4)),
                child: Text(badge, style: TextStyle(
                    color:      color, fontSize: 8,
                    fontWeight: FontWeight.w900, letterSpacing: 0.5))),
            ],
          ])),
        ]));

  Widget _rowDiv() => Container(height: 1, color: _border);

  Widget _actionBtn(IconData icon, Color color, String label, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 38, height: 38,
            decoration: BoxDecoration(
              color:  color.withOpacity(0.18),
              shape:  BoxShape.circle,
              border: Border.all(color: color.withOpacity(0.40))),
            child: Icon(icon, color: color, size: 17)),
          const SizedBox(height: 4),
          Text(label, style: GoogleFonts.rajdhani(
              color: _textSub, fontSize: 9, fontWeight: FontWeight.w800)),
        ]));

  Widget _actionBtnHighlight(IconData icon, Gradient gradient, Color iconColor,
      String label, VoidCallback onTap, {String? badge}) =>
      GestureDetector(
        onTap: onTap,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Stack(clipBehavior: Clip.none, children: [
            Container(
              width: 38, height: 38,
              decoration: BoxDecoration(
                gradient:  gradient,
                shape:     BoxShape.circle,
                boxShadow: [
                  BoxShadow(color: _geofenceColor.withOpacity(0.45), blurRadius: 10)]),
              child: Icon(icon, color: iconColor, size: 18)),
            if (badge != null)
              Positioned(right: -4, top: -4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    gradient:     const LinearGradient(
                        colors: [_statusGreen, Color(0xff00b880)]),
                    borderRadius: BorderRadius.circular(5)),
                  child: Text(badge, style: const TextStyle(
                      color: Colors.white, fontSize: 7, fontWeight: FontWeight.w900)))),
          ]),
          const SizedBox(height: 4),
          Text(label, style: GoogleFonts.rajdhani(
              color: _textSub, fontSize: 9, fontWeight: FontWeight.w800)),
        ]));

  // ── Geofence sheet ────────────────────────────────────────────────────────
  void _openCreativeGeofenceSheet(VehicleModel v) {
    showModalBottomSheet(
      context:            context,
      isScrollControlled: true,
      backgroundColor:    Colors.transparent,
      barrierColor:       Colors.black.withOpacity(0.65),
      builder: (_) => _GeofenceLiveSheet(
        vehicle:        v,
        geofences:      _geofences,
        states:         _states,
        geofenceInside: _geofenceInside,
        fleet:          _fleet,
        pulseCtrl:      _pulseCtrl,
        isDark:         _isDark,
        onOpenEditor:   () {
          Navigator.pop(context);
          _openGeofenceScreen(v);
        },
        onDeleteFence: (fenceId) {
          _fleet?.deleteGeofence(fenceId);
          _loadGeofences();
          setState(() {});
        },
        onToggleFence: (fenceId, activate) {
          final idx = _geofences.indexWhere((f) => f.id == fenceId);
          if (idx >= 0) {
            final updated = _geofences[idx].copyWith(
                status: activate ? GeofenceStatus.active : GeofenceStatus.inactive);
            _fleet?.addOrUpdateGeofence(updated);
            _loadGeofences();
            setState(() {});
          }
        },
      ),
    );
  }

  void _openGeofenceScreen(VehicleModel v) {
    final vehiclePos = _states[v.id]?.smoothPos ?? _kFallbackCenter;
    Navigator.push(context, MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => GeofenceScreen(
        vehicleId:       v.id,
        vehicleName:     v.displayName,
        currentPosition: vehiclePos,
        initialMapCenter: vehiclePos,
        initialZoom:     15.0,
        onGeofenceSaved: (GeofenceModel fence) {
          _fleet?.addOrUpdateGeofence(fence);
          _loadGeofences();
        },
      ),
    )).then((_) { if (mounted) { _loadGeofences(); setState(() {}); } });
  }

  void _selectVehicle(VehicleModel v) {
    final prev = _activeId;
    setState(() { _activeId = v.id; });
    if (prev != null) _markerCache.remove(prev);
    _markerCache.remove(v.id);
    _markersDirty = true; _markerSnap = null;
    _rebuildPolylines(v.id, _states[v.id]?.isMoving ?? false);

    final s = _states[v.id];
    LatLng? pos = s?.smoothPos;

    if (pos == null) {
      final rawLat = _parseDouble(v.lat);
      final rawLng = _parseDouble(v.lng);
      if (rawLat != null && rawLng != null && !(rawLat == 0.0 && rawLng == 0.0)) {
        final corrected = _applyOffset(rawLat, rawLng);
        _validators[v.id] ??= _CoordValidator();
        pos = _validators[v.id]!.validate(corrected.latitude, corrected.longitude);
      }
    }

    if (pos != null && (pos.latitude != 0.0 || pos.longitude != 0.0)) {
      _followCam = true;
      _mapCtrl?.animateCamera(CameraUpdate.newCameraPosition(
          CameraPosition(
              target:  pos, zoom: 17.0, tilt: 55,
              bearing: s?.heading ?? 0)));
      _updateLiveAddress(v.id, pos.latitude, pos.longitude);
    }
  }

  void _centerAll(List<VehicleModel> vehicles) {
    final pts = <LatLng>[];
    for (final v in vehicles) {
      LatLng? p = _states[v.id]?.smoothPos;
      if (p != null && (p.latitude == 0.0 && p.longitude == 0.0)) p = null;

      if (p == null) {
        final rawLat = _parseDouble(v.lat);
        final rawLng = _parseDouble(v.lng);
        if (rawLat != null && rawLng != null && !(rawLat == 0.0 && rawLng == 0.0)) {
          final corrected = _applyOffset(rawLat, rawLng);
          _validators[v.id] ??= _CoordValidator();
          p = _validators[v.id]!.validate(corrected.latitude, corrected.longitude);
        }
      }
      if (p != null) pts.add(p);
    }
    if (pts.isEmpty) {
      _mapCtrl?.animateCamera(CameraUpdate.newCameraPosition(
          const CameraPosition(target: _kFallbackCenter, zoom: _kFallbackZoom)));
      return;
    }
    if (pts.length == 1) {
      _mapCtrl?.animateCamera(CameraUpdate.newCameraPosition(
          CameraPosition(target: pts.first, zoom: 15)));
      return;
    }
    double minLat = 90, maxLat = -90, minLng = 180, maxLng = -180;
    for (final p in pts) {
      minLat = math.min(minLat, p.latitude);  maxLat = math.max(maxLat, p.latitude);
      minLng = math.min(minLng, p.longitude); maxLng = math.max(maxLng, p.longitude);
    }
    _mapCtrl?.animateCamera(CameraUpdate.newLatLngBounds(
        LatLngBounds(
            southwest: LatLng(minLat - 0.04, minLng - 0.04),
            northeast: LatLng(maxLat + 0.04, maxLng + 0.04)), 80));
  }

  Future<void> _openMaps(double lat, double lng) async {
    final uri = Uri.parse(
        'https://www.google.com/maps/search/?api=1&query=$lat,$lng');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _showSnack(String msg, {Duration? duration, Color? color}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content:         Text(msg, style: GoogleFonts.rajdhani(
          color: Colors.white, fontSize: 13)),
      backgroundColor: color ?? _cardM,
      duration:        duration ?? const Duration(seconds: 3)));
  }

  void _showCommandSheet(VehicleModel v) {
    showModalBottomSheet(
      context:         context,
      backgroundColor: _card,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) {
        final cmds = [
          (Icons.lock_rounded,                 _statusRed,   'Cut Engine'),
          (Icons.lock_open_rounded,            _statusGreen, 'Restore Engine'),
          (Icons.notifications_active_rounded, _accentBlue,  'Sound Horn'),
          (Icons.refresh_rounded,              _accentBlue,  'Reboot Device'),
          (Icons.location_on_rounded,          _statusGreen, 'Request Location'),
          (Icons.settings_rounded,             Colors.white, 'Device Settings'),
        ];
        return Container(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 36, height: 3, margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                    color: _border, borderRadius: BorderRadius.circular(10))),
            VehicleImageWidget(
                type:  v.vehicleTypeKey,
                color: vehicleTypeColor(v.vehicleTypeKey), size: 56),
            const SizedBox(height: 6),
            Text(v.displayName, style: GoogleFonts.rajdhani(
                color: _textPrimary, fontSize: 14, fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10, runSpacing: 10,
              children: cmds.map((c) => GestureDetector(
                onTap: () {
                  Navigator.pop(context);
                  _showSnack('${c.$3} → ${v.displayName}');
                  _fleet?.sendCommand(v.id, c.$3);
                },
                child: Container(
                  width: 96,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    color:        c.$2.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(14),
                    border:       Border.all(color: c.$2.withOpacity(0.40))),
                  child: Column(children: [
                    Icon(c.$1, color: c.$2, size: 22),
                    const SizedBox(height: 6),
                    Text(c.$3, textAlign: TextAlign.center, style: GoogleFonts.rajdhani(
                        color: c.$2, fontSize: 10, fontWeight: FontWeight.w800)),
                  ])))).toList()),
          ]));
      });
  }

  // ── Utilities ─────────────────────────────────────────────────────────────
  double _haversineKm(LatLng a, LatLng b) {
    const r  = 6371.0;
    final dL = (b.latitude  - a.latitude)  * math.pi / 180;
    final dG = (b.longitude - a.longitude) * math.pi / 180;
    final s  = math.sin(dL / 2);
    final t  = math.sin(dG / 2);
    return 2 * r * math.asin(math.sqrt(
        s * s + math.cos(a.latitude * math.pi / 180) *
                math.cos(b.latitude * math.pi / 180) * t * t));
  }

  String _compassLabel(double deg) {
    const d = ['N','NE','E','SE','S','SW','W','NW'];
    return d[((deg % 360) / 45).floor() % 8];
  }

  String _timeAgo(DateTime dt) {
    final d = DateTime.now().difference(dt);
    if (d.inSeconds < 10) return 'just now';
    if (d.inSeconds < 60) return '${d.inSeconds}s ago';
    if (d.inMinutes < 60) return '${d.inMinutes}m ago';
    if (d.inHours   < 24) return '${d.inHours}h ago';
    return '${d.inDays}d ago';
  }

String _fmtParked(Duration d) {
    if (d.inSeconds <= 0) return '—';
    final days    = d.inDays;
    final hours   = d.inHours   % 24;
    final minutes = d.inMinutes % 60;
    final seconds = d.inSeconds % 60;
    if (days >= 1)    return '${days}d ${hours}h';
    if (hours >= 1)   return '${hours}h ${minutes}m';
    if (minutes >= 1) return '${minutes}m ${seconds}s';
    return '${seconds}s';
  }
  @override
  void dispose() {
    _ticker?.dispose();
    _engineTimer?.cancel();
    _camTimer?.cancel();
    _glowTimer?.cancel();
    _wanwayDataTimer?.cancel();
    _clockTimer?.cancel();
    _pulseCtrl.dispose();
    _glowCtrl.dispose();
    _driveTick.dispose();
    _fleet?.setVehicleMovementHandler(null);
    super.dispose();
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// CREATIVE LIVE GEOFENCE SHEET WIDGET (unchanged from v3.0)
// ═════════════════════════════════════════════════════════════════════════════
class _GeofenceLiveSheet extends StatefulWidget {
  final VehicleModel              vehicle;
  final List<GeofenceModel>       geofences;
  final Map<String, _VState>      states;
  final Map<String, bool>         geofenceInside;
  final FleetProvider?            fleet;
  final AnimationController       pulseCtrl;
  final bool                      isDark;
  final VoidCallback              onOpenEditor;
  final void Function(String id)  onDeleteFence;
  final void Function(String id, bool activate) onToggleFence;

  const _GeofenceLiveSheet({
    required this.vehicle,
    required this.geofences,
    required this.states,
    required this.geofenceInside,
    required this.fleet,
    required this.pulseCtrl,
    required this.isDark,
    required this.onOpenEditor,
    required this.onDeleteFence,
    required this.onToggleFence,
  });

  @override
  State<_GeofenceLiveSheet> createState() => _GeofenceLiveSheetState();
}

class _GeofenceLiveSheetState extends State<_GeofenceLiveSheet>
    with TickerProviderStateMixin {

  late AnimationController _ringCtrl;
  Timer? _refreshTimer;

  Color get _card => widget.isDark ? _cardDark : _cardLight;
  Color get _cardM => widget.isDark ? _cardMid : _cardMidLight;
  Color get _textP => widget.isDark ? Colors.white : _textDark;
  Color get _textS => widget.isDark ? const Color(0xffe8f0ff) : Colors.black87;
  Color get _bdr   => widget.isDark
      ? Colors.white.withOpacity(0.14)
      : Colors.black.withOpacity(0.10);

  @override
  void initState() {
    super.initState();
    _ringCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 2))
        ..repeat();
    _refreshTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ringCtrl.dispose();
    _refreshTimer?.cancel();
    super.dispose();
  }

  List<GeofenceModel> get _relevantFences => widget.geofences
      .where((f) => f.vehicleId == widget.vehicle.id || f.vehicleId == 'all')
      .toList();

  bool _isInside(GeofenceModel fence) =>
      widget.geofenceInside['${fence.id}_${widget.vehicle.id}'] ?? false;

  @override
  Widget build(BuildContext context) {
    final fences = _relevantFences;
    final vColor = vehicleTypeColor(widget.vehicle.vehicleTypeKey);

    return DraggableScrollableSheet(
      initialChildSize: 0.60,
      minChildSize:     0.40,
      maxChildSize:     0.92,
      builder: (_, scrollCtrl) => Container(
        decoration: BoxDecoration(
          color:        _card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border:       Border.all(color: vColor.withOpacity(0.25)),
          boxShadow: [
            BoxShadow(color: vColor.withOpacity(0.18), blurRadius: 40,
                offset: const Offset(0, -8)),
            BoxShadow(color: Colors.black.withOpacity(0.5), blurRadius: 24)]),
        child: Column(children: [
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topLeft, end: Alignment.bottomRight,
                  colors: [vColor.withOpacity(0.18), _accentPurple.withOpacity(0.10)]),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28))),
            child: Column(children: [
              const SizedBox(height: 10),
              Center(child: Container(
                width: 40, height: 4,
                decoration: BoxDecoration(
                    color:        vColor.withOpacity(0.50),
                    borderRadius: BorderRadius.circular(10)))),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
                child: Row(children: [
                  AnimatedBuilder(
                    animation: _ringCtrl,
                    builder: (_, __) => Stack(alignment: Alignment.center, children: [
                      Container(
                        width: 52, height: 52,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _geofenceColor.withOpacity(
                              0.08 + 0.07 * math.sin(_ringCtrl.value * 2 * math.pi)),
                          border: Border.all(
                              color: _geofenceColor.withOpacity(
                                  0.25 + 0.20 * math.sin(_ringCtrl.value * 2 * math.pi)),
                              width: 1.5))),
                      Container(
                        width: 36, height: 36,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(colors: [
                            _geofenceColor.withOpacity(0.70),
                            _accentPurple.withOpacity(0.80)]),
                          boxShadow: [BoxShadow(
                              color: _geofenceColor.withOpacity(
                                  0.40 + 0.20 * math.sin(_ringCtrl.value * 2 * math.pi)),
                              blurRadius: 12)]),
                        child: const Icon(Icons.radar_rounded,
                            color: Colors.white, size: 20)),
                    ])),
                  const SizedBox(width: 14),
                  Expanded(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('GEOFENCE MANAGER', style: GoogleFonts.rajdhani(
                          color: _textP, fontSize: 16,
                          fontWeight: FontWeight.w900, letterSpacing: 1.2)),
                      const SizedBox(height: 3),
                      Row(children: [
                        Text(widget.vehicle.displayName, style: GoogleFonts.rajdhani(
                            color: vColor, fontSize: 12, fontWeight: FontWeight.w800)),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color:        fences.isEmpty
                                ? _textS.withOpacity(0.15)
                                : _geofenceColor.withOpacity(0.20),
                            borderRadius: BorderRadius.circular(5),
                            border:       Border.all(
                                color: fences.isEmpty
                                    ? Colors.transparent
                                    : _geofenceColor.withOpacity(0.50))),
                          child: Text('${fences.length} ZONES',
                              style: GoogleFonts.rajdhani(
                                  color: fences.isEmpty ? _textS : _geofenceColor,
                                  fontSize: 9, fontWeight: FontWeight.w900))),
                      ]),
                    ])),
                  GestureDetector(
                    onTap: widget.onOpenEditor,
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        gradient:     const LinearGradient(
                            colors: [_accentBlue, _accentPurple]),
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [BoxShadow(
                            color: _accentBlue.withOpacity(0.40), blurRadius: 12)]),
                      child: const Icon(Icons.add_location_alt_rounded,
                          color: Colors.white, size: 20))),
                ])),
            ])),

          Container(
            margin:  const EdgeInsets.fromLTRB(16, 0, 16, 0),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color:        _cardM.withOpacity(0.80),
              borderRadius: BorderRadius.circular(14),
              border:       Border.all(color: _bdr)),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
              _statChip('ACTIVE',
                  '${fences.where((f) => f.status == GeofenceStatus.active).length}',
                  _statusGreen),
              _vDivider(),
              _statChip('TRIGGERED',
                  '${fences.where((f) => f.status == GeofenceStatus.triggered).length}',
                  _statusOrange),
              _vDivider(),
              _statChip('INACTIVE',
                  '${fences.where((f) => f.status == GeofenceStatus.inactive).length}',
                  _textS),
              _vDivider(),
              _statChip('INSIDE NOW',
                  '${fences.where((f) => _isInside(f)).length}', _accentBlue),
            ])),

          const SizedBox(height: 10),

          Expanded(
            child: fences.isEmpty
                ? _buildEmptyState()
                : ListView.builder(
                    controller:  scrollCtrl,
                    padding:     const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    itemCount:   fences.length,
                    itemBuilder: (_, i) => _buildFenceCard(fences[i]))),

          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(children: [
                Expanded(child: GestureDetector(
                  onTap: widget.onOpenEditor,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: BoxDecoration(
                      gradient:     const LinearGradient(
                          colors: [_accentBlue, _accentPurple]),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [BoxShadow(
                          color: _accentBlue.withOpacity(0.40), blurRadius: 16)]),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const Icon(Icons.add_circle_outline_rounded,
                          color: Colors.white, size: 18),
                      const SizedBox(width: 8),
                      Text('CREATE NEW ZONE', style: GoogleFonts.rajdhani(
                          color: Colors.white, fontSize: 13,
                          fontWeight: FontWeight.w900, letterSpacing: 1)),
                    ])))),
              ])),
          ),
        ]),
      ),
    );
  }

  Widget _buildFenceCard(GeofenceModel fence) {
    final inside      = _isInside(fence);
    final isActive    = fence.status == GeofenceStatus.active;
    final isTriggered = fence.status == GeofenceStatus.triggered;
    final fenceColor  = isTriggered
        ? _statusOrange
        : (isActive ? _geofenceColor : _textS);

    return AnimatedBuilder(
      animation: _ringCtrl,
      builder: (_, __) {
        final pulse = math.sin(_ringCtrl.value * 2 * math.pi);
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color:        _cardM.withOpacity(0.92),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: inside
                  ? _accentBlue.withOpacity(0.55 + 0.20 * pulse)
                  : fenceColor.withOpacity(0.25),
              width: inside ? 1.5 : 1.0),
            boxShadow: [
              if (inside)
                BoxShadow(
                    color:     _accentBlue.withOpacity(0.18 + 0.10 * pulse),
                    blurRadius: 16 + 6 * pulse),
              if (isTriggered)
                BoxShadow(
                    color:     _statusOrange.withOpacity(0.15 + 0.08 * pulse),
                    blurRadius: 12)]),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
              child: Row(children: [
                Stack(alignment: Alignment.center, children: [
                  if (inside && isActive)
                    Container(
                      width: 48, height: 48,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _accentBlue.withOpacity(0.10 + 0.08 * pulse))),
                  Container(
                    width: 38, height: 38,
                    decoration: BoxDecoration(
                      shape:    BoxShape.circle,
                      gradient: LinearGradient(colors: inside
                          ? [_accentBlue.withOpacity(0.80), _accentPurple.withOpacity(0.80)]
                          : [fenceColor.withOpacity(0.50), fenceColor.withOpacity(0.30)])),
                    child: Icon(
                      fence.type == GeofenceType.polygon
                          ? Icons.pentagon_rounded
                          : Icons.circle_outlined,
                      color: Colors.white, size: 20)),
                ]),
                const SizedBox(width: 12),
                Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(fence.name, style: GoogleFonts.rajdhani(
                        color: _textP, fontSize: 14, fontWeight: FontWeight.w800),
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 3),
                    Row(children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 400),
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color:        inside
                              ? _accentBlue.withOpacity(0.22)
                              : Colors.white.withOpacity(0.07),
                          borderRadius: BorderRadius.circular(5),
                          border:       Border.all(
                              color: inside
                                  ? _accentBlue.withOpacity(0.60 + 0.20 * pulse)
                                  : _bdr)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Container(
                            width: 5, height: 5,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: inside
                                  ? _accentBlue.withOpacity(0.80 + 0.20 * pulse)
                                  : Colors.white24)),
                          const SizedBox(width: 4),
                          Text(inside ? 'INSIDE' : 'OUTSIDE',
                              style: GoogleFonts.rajdhani(
                                  color: inside ? _accentBlue : _textS,
                                  fontSize: 8, fontWeight: FontWeight.w900)),
                        ])),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                        decoration: BoxDecoration(
                          color:        _statusOrange.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(5)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(_alertIcon(fence.alertType),
                              color: _statusOrange, size: 8),
                          const SizedBox(width: 3),
                          Text(_alertLabel(fence.alertType),
                              style: GoogleFonts.rajdhani(
                                  color: _statusOrange, fontSize: 8,
                                  fontWeight: FontWeight.w800)),
                        ])),
                      if (fence.radius != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(
                            color:        fenceColor.withOpacity(0.14),
                            borderRadius: BorderRadius.circular(5)),
                          child: Text(
                              '${fence.radius!.toStringAsFixed(0)}m',
                              style: GoogleFonts.rajdhani(
                                  color: fenceColor, fontSize: 8,
                                  fontWeight: FontWeight.w800))),
                      ],
                    ]),
                  ])),
                Column(mainAxisSize: MainAxisSize.min, children: [
                  GestureDetector(
                    onTap: () => widget.onToggleFence(fence.id, !isActive),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      width: 38, height: 20,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        color:        isActive
                            ? _statusGreen.withOpacity(0.30)
                            : Colors.white.withOpacity(0.08),
                        border: Border.all(
                            color: isActive
                                ? _statusGreen.withOpacity(0.70)
                                : Colors.white.withOpacity(0.20))),
                      child: Align(
                        alignment: isActive
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          width: 14, height: 14,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isActive ? _statusGreen : Colors.white38,
                            boxShadow: isActive
                                ? [BoxShadow(
                                    color:     _statusGreen.withOpacity(0.50),
                                    blurRadius: 4)]
                                : null))))),
                  const SizedBox(height: 6),
                  GestureDetector(
                    onTap: () {
                      widget.onDeleteFence(fence.id);
                      Navigator.pop(context);
                    },
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color:        _statusRed.withOpacity(0.14),
                        borderRadius: BorderRadius.circular(7),
                        border:       Border.all(color: _statusRed.withOpacity(0.35))),
                      child: const Icon(Icons.delete_outline_rounded,
                          color: _statusRed, size: 14))),
                ]),
              ])),

            if (isTriggered)
              Container(
                margin:  const EdgeInsets.fromLTRB(12, 0, 12, 10),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color:        _statusOrange.withOpacity(0.14),
                  borderRadius: BorderRadius.circular(10),
                  border:       Border.all(color: _statusOrange.withOpacity(0.45))),
                child: Row(children: [
                  AnimatedBuilder(
                    animation: _ringCtrl,
                    builder: (_, __) => Icon(Icons.warning_amber_rounded,
                        color: _statusOrange.withOpacity(
                            0.7 + 0.3 * math.sin(_ringCtrl.value * 2 * math.pi)),
                        size: 14)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(
                    fence.triggeredAt != null
                        ? 'Triggered ${_timeAgo(fence.triggeredAt!)}'
                        : 'Fence was triggered',
                    style: GoogleFonts.rajdhani(
                        color: _statusOrange, fontSize: 10,
                        fontWeight: FontWeight.w800))),
                ])),
          ]),
        );
      },
    );
  }

  Widget _buildEmptyState() => Center(
    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Container(
        width: 80, height: 80,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(colors: [
            _geofenceColor.withOpacity(0.20),
            _accentPurple.withOpacity(0.15)]),
          border: Border.all(color: _geofenceColor.withOpacity(0.35), width: 2)),
        child: const Icon(Icons.radar_rounded, color: _geofenceColor, size: 36)),
      const SizedBox(height: 20),
      Text('No Zones Configured', style: GoogleFonts.rajdhani(
          color: _textP, fontSize: 18, fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      Text(
          'Create a geofence zone to monitor\nwhen ${widget.vehicle.displayName} enters or exits.',
          textAlign: TextAlign.center,
          style: GoogleFonts.rajdhani(
              color: _textS, fontSize: 13, fontWeight: FontWeight.w600)),
      const SizedBox(height: 24),
      GestureDetector(
        onTap: widget.onOpenEditor,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          decoration: BoxDecoration(
            gradient:     const LinearGradient(colors: [_accentBlue, _accentPurple]),
            borderRadius: BorderRadius.circular(14),
            boxShadow: [BoxShadow(
                color: _accentBlue.withOpacity(0.40), blurRadius: 16)]),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.add_location_alt_rounded,
                color: Colors.white, size: 18),
            const SizedBox(width: 8),
            Text('ADD ZONE', style: GoogleFonts.rajdhani(
                color: Colors.white, fontSize: 13,
                fontWeight: FontWeight.w900, letterSpacing: 1)),
          ]))),
    ]));

  Widget _statChip(String label, String val, Color color) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        Text(val, style: GoogleFonts.orbitron(
            color: color, fontSize: 16, fontWeight: FontWeight.w900)),
        const SizedBox(height: 2),
        Text(label, style: GoogleFonts.rajdhani(
            color: _textS, fontSize: 7,
            fontWeight: FontWeight.w800, letterSpacing: 0.5)),
      ]);

  Widget _vDivider() =>
      Container(width: 1, height: 30, color: _bdr);

  IconData _alertIcon(GeofenceAlertType t) {
    switch (t) {
      case GeofenceAlertType.entry:  return Icons.login_rounded;
      case GeofenceAlertType.exit:   return Icons.logout_rounded;
      case GeofenceAlertType.both:   return Icons.swap_horiz_rounded;
      default:                       return Icons.notifications_rounded;
    }
  }

  String _alertLabel(GeofenceAlertType t) {
    switch (t) {
      case GeofenceAlertType.entry:  return 'ENTRY';
      case GeofenceAlertType.exit:   return 'EXIT';
      case GeofenceAlertType.both:   return 'BOTH';
      default:                       return 'ALERT';
    }
  }

  String _timeAgo(DateTime dt) {
    final d = DateTime.now().difference(dt);
    if (d.inSeconds < 60) return '${d.inSeconds}s ago';
    if (d.inMinutes < 60) return '${d.inMinutes}m ago';
    return '${d.inHours}h ago';
  }
}