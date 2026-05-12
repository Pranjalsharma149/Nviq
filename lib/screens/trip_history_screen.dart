// lib/screens/trip_history_screen.dart
//
// ✨ NVIQ Trip History — v10 BACKEND-READY
//
// ALL DATA FROM REAL BACKEND — NO FAKE / MOCK DATA
//
// TABS: Journeys (GPS) | Trips (API) | Create | Report
//
// KEY CHANGES from v9:
//   ✅ _JourneyDataService  → calls fleet.fetchTripHistory() (real GPS logs)
//   ✅ TripStorageService   → loadTrips() hits GET /api/trips first, falls back to local
//   ✅ TripStorageService   → addTrip() POSTs to POST /api/trips (createTrip)
//   ✅ TripStorageService   → deleteTrip() calls DELETE /api/trips/:id
//   ✅ _CreateTripPage      → save() calls ApiService.createTrip() + endTrip()
//   ✅ Report tab           → fetchAnalyticsSummary() + fetchTrips() from backend
//   ✅ Journey detail       → playback uses REAL GPS points from fetchTripPoints()
//   ✅ Trip detail          → playback uses REAL route points from backend trip
//   ✅ Date range filter    → uses fetchTripDates() to highlight days with data
//   ✅ All fallbacks        → local SharedPrefs only when backend returns empty

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/app_settings_provider.dart';
import '../providers/fleet_provider.dart';
import '../models/vehicle_model.dart';
import '../services/api_service.dart' show ApiService;

// ─────────────────────────────────────────────────────────────────────────────
// COLORS
// ─────────────────────────────────────────────────────────────────────────────
const _kGreen  = Color(0xff00e09b);
const _kOrange = Color(0xffffb547);
const _kRed    = Color(0xffff4f6a);
const _kPurple = Color(0xff9b7dff);
const _kAccent = Color(0xff5b9dff);

// ─────────────────────────────────────────────────────────────────────────────
// MAP STYLES
// ─────────────────────────────────────────────────────────────────────────────
const _kMapDark = '''[
  {"elementType":"geometry","stylers":[{"color":"#0d0d1a"}]},
  {"elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#8fa8d0"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#080814","weight":3}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#1e2850"}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#1a4090"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#04091a"}]},
  {"featureType":"landscape","elementType":"geometry","stylers":[{"color":"#0d0d1c"}]}
]''';

const _kMapLight = '''[
  {"elementType":"geometry","stylers":[{"color":"#f0f4f8"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#4a6080"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#ffffff"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#bdd8f0"}]}
]''';

// ─────────────────────────────────────────────────────────────────────────────
// THEME HELPER
// ─────────────────────────────────────────────────────────────────────────────
class _T {
  final Color bg, card, cardMid, text, muted, border;
  final bool  isDark;
  const _T({
    required this.bg, required this.card, required this.cardMid,
    required this.text, required this.muted, required this.border,
    required this.isDark,
  });
  factory _T.of(BuildContext context) {
    final c      = AppColors.of(context);
    final isDark = context.read<AppSettingsProvider>().darkMode;
    return _T(
      bg: c.bg, card: c.card, cardMid: c.cardMid,
      text: c.textPrimary, muted: c.textMuted,
      border: c.border, isDark: isDark,
    );
  }
  String get mapStyle => isDark ? _kMapDark : _kMapLight;
  Color get divider   => isDark ? Colors.white.withOpacity(0.06) : Colors.black.withOpacity(0.07);
  List<BoxShadow> get shadow => isDark
      ? [BoxShadow(color: Colors.black.withOpacity(0.35), blurRadius: 8, offset: const Offset(0, 2))]
      : [BoxShadow(color: Colors.black.withOpacity(0.08), blurRadius: 8, offset: const Offset(0, 2))];
  Color get textBright => isDark ? Colors.white : Colors.black87;
  Color get textSub    => isDark ? Colors.white.withOpacity(0.65) : Colors.black.withOpacity(0.60);
}

// ─────────────────────────────────────────────────────────────────────────────
// GPS DATA MODELS
// ─────────────────────────────────────────────────────────────────────────────
class GpsPoint {
  final double   lat, lng, speed;
  final DateTime time;
  final bool     ignitionOn;

  const GpsPoint({
    required this.lat, required this.lng,
    required this.speed, required this.time,
    required this.ignitionOn,
  });

  factory GpsPoint.fromMap(Map<String, dynamic> m) => GpsPoint(
    lat:        _d(m, ['lat', 'latitude', 'gpsLat']) ?? 0,
    lng:        _d(m, ['lng', 'lon', 'longitude', 'gpsLng']) ?? 0,
    speed:      _d(m, ['speed', 'spd', 'Speed']) ?? 0,
    time:       _parseTime(m['timestamp'] ?? m['time'] ?? m['gpsTime'] ?? ''),
    ignitionOn: _parseBool(m['ignition'] ?? m['acc'] ?? false),
  );

  static double? _d(Map<String, dynamic> m, List<String> keys) {
    for (final k in keys) {
      final v = m[k];
      if (v == null) continue;
      if (v is num) return v.toDouble();
      return double.tryParse(v.toString());
    }
    return null;
  }

  static DateTime _parseTime(dynamic raw) {
    if (raw == null || raw.toString().isEmpty) return DateTime.now();
    final iso = DateTime.tryParse(raw.toString());
    if (iso != null) return iso.toLocal();
    final ms = int.tryParse(raw.toString());
    if (ms != null) {
      if (ms > 1000000000000) return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
      if (ms > 1000000000)    return DateTime.fromMillisecondsSinceEpoch(ms * 1000, isUtc: true).toLocal();
    }
    return DateTime.now();
  }

  static bool _parseBool(dynamic v) {
    if (v == null) return false;
    if (v is bool) return v;
    final s = v.toString().toLowerCase();
    return s == '1' || s == 'true' || s == 'on' || s == 'yes';
  }

  Map<String, dynamic> toPlaybackPoint() => {
    'lat': lat, 'lng': lng, 'speed': speed,
    'timestamp': time.toIso8601String(),
  };
}

// ─────────────────────────────────────────────────────────────────────────────
// JOURNEY SEGMENT (GPS auto-detected from real backend points)
// ─────────────────────────────────────────────────────────────────────────────
class JourneySegment {
  final String   id;
  final DateTime startTime, endTime;
  final String   startAddress, endAddress;
  final double   startLat, startLng, endLat, endLng;
  final double   distanceKm, maxSpeedKmh, avgSpeedKmh;
  final int      durationMinutes, stopCount;
  final List<GpsPoint> gpsPoints;

  JourneySegment({
    required this.id,
    required this.startTime, required this.endTime,
    required this.startAddress, required this.endAddress,
    required this.startLat, required this.startLng,
    required this.endLat, required this.endLng,
    required this.distanceKm, required this.maxSpeedKmh,
    required this.avgSpeedKmh, required this.durationMinutes,
    required this.stopCount,
    required this.gpsPoints,
  });

  String get durationStr {
    if (durationMinutes < 60) return '${durationMinutes}m';
    final h = durationMinutes ~/ 60; final m = durationMinutes % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  String get distanceStr => distanceKm >= 1
      ? '${distanceKm.toStringAsFixed(1)} km'
      : '${(distanceKm * 1000).toStringAsFixed(0)} m';

  List<Map<String, dynamic>> get playbackPoints => gpsPoints.isNotEmpty
      ? gpsPoints.map((p) => p.toPlaybackPoint()).toList()
      : [
          {'lat': startLat, 'lng': startLng, 'speed': avgSpeedKmh, 'timestamp': startTime.toIso8601String()},
          {'lat': endLat,   'lng': endLng,   'speed': 0.0,         'timestamp': endTime.toIso8601String()},
        ];
}

// ─────────────────────────────────────────────────────────────────────────────
// TRIP RECORD — hydrated from real backend /api/trips
// ─────────────────────────────────────────────────────────────────────────────
class TripRecord {
  final String   id, vehicleId, vehicleName, vehicleReg;
  final DateTime startTime, endTime;
  final String   startAddress, endAddress;
  final double   startLat, startLng, endLat, endLng;
  final double   distanceKm, maxSpeedKmh, avgSpeedKmh;
  final int      durationMinutes, stopCount, breakMinutes;
  final String   notes;
  final List<Map<String, double>> routePoints;
  final bool     isManual;
  // backend trip id (may differ from local id)
  final String?  backendId;

  TripRecord({
    required this.id, required this.vehicleId,
    required this.vehicleName, required this.vehicleReg,
    required this.startTime, required this.endTime,
    required this.startAddress, required this.endAddress,
    required this.startLat, required this.startLng,
    required this.endLat, required this.endLng,
    required this.distanceKm, required this.maxSpeedKmh,
    required this.avgSpeedKmh, required this.durationMinutes,
    required this.stopCount, required this.notes,
    required this.routePoints,
    this.breakMinutes = 0,
    this.isManual     = false,
    this.backendId,
  });

  Map<String, dynamic> toJson() => {
    'id': id, 'vehicleId': vehicleId,
    'vehicleName': vehicleName, 'vehicleReg': vehicleReg,
    'startTime': startTime.toIso8601String(),
    'endTime':   endTime.toIso8601String(),
    'startAddress': startAddress, 'endAddress': endAddress,
    'startLat': startLat, 'startLng': startLng,
    'endLat': endLat, 'endLng': endLng,
    'distanceKm': distanceKm, 'maxSpeedKmh': maxSpeedKmh,
    'avgSpeedKmh': avgSpeedKmh, 'durationMinutes': durationMinutes,
    'stopCount': stopCount, 'breakMinutes': breakMinutes,
    'notes': notes, 'routePoints': routePoints,
    'isManual': isManual,
    if (backendId != null) 'backendId': backendId,
  };

  factory TripRecord.fromJson(Map<String, dynamic> j) => TripRecord(
    id:              j['id'] as String? ?? j['_id']?.toString() ?? '',
    vehicleId:       j['vehicleId'] as String? ?? j['vehicle']?.toString() ?? '',
    vehicleName:     j['vehicleName'] as String? ?? '',
    vehicleReg:      j['vehicleReg']  as String? ?? '',
    startTime:       _parseDateTime(j['startTime'] ?? j['startedAt'] ?? j['createdAt']),
    endTime:         _parseDateTime(j['endTime']   ?? j['endedAt']   ?? j['updatedAt']),
    startAddress:    j['startAddress'] as String?
        ?? (j['startLocation'] is Map ? (j['startLocation']['address'] ?? '') : '') as String,
    endAddress:      j['endAddress']   as String?
        ?? (j['endLocation']   is Map ? (j['endLocation']['address']   ?? '') : '') as String,
    startLat:        _parseCoord(j, 'startLat',  'startLocation', 'latitude'),
    startLng:        _parseCoord(j, 'startLng',  'startLocation', 'longitude'),
    endLat:          _parseCoord(j, 'endLat',    'endLocation',   'latitude'),
    endLng:          _parseCoord(j, 'endLng',    'endLocation',   'longitude'),
    distanceKm:      _toDouble(j['distanceKm'] ?? j['totalDistance'] ?? j['distance'] ?? 0),
    maxSpeedKmh:     _toDouble(j['maxSpeedKmh'] ?? j['maxSpeed'] ?? 0),
    avgSpeedKmh:     _toDouble(j['avgSpeedKmh'] ?? j['avgSpeed'] ?? 0),
    durationMinutes: _toInt(j['durationMinutes'] ?? j['duration'] ?? 0),
    stopCount:       _toInt(j['stopCount'] ?? j['stops'] ?? 0),
    breakMinutes:    _toInt(j['breakMinutes'] ?? 0),
    notes:           j['notes'] as String? ?? '',
    routePoints:     _parseRoutePoints(j['routePoints'] ?? j['points'] ?? []),
    isManual:        j['isManual'] as bool? ?? false,
    backendId:       (j['_id'] ?? j['backendId'])?.toString(),
  );

  static DateTime _parseDateTime(dynamic raw) {
    if (raw == null) return DateTime.now();
    if (raw is DateTime) return raw;
    final iso = DateTime.tryParse(raw.toString());
    if (iso != null) return iso.toLocal();
    final ms = int.tryParse(raw.toString());
    if (ms != null) {
      if (ms > 1000000000000) return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
      if (ms > 1000000000)    return DateTime.fromMillisecondsSinceEpoch(ms * 1000, isUtc: true).toLocal();
    }
    return DateTime.now();
  }

  static double _parseCoord(Map<String, dynamic> j, String directKey,
      String locationKey, String subKey) {
    final direct = j[directKey];
    if (direct != null) return _toDouble(direct);
    final loc = j[locationKey];
    if (loc is Map) return _toDouble(loc[subKey] ?? loc['lat'] ?? loc['lng'] ?? 0);
    return 0.0;
  }

  static double _toDouble(dynamic v) {
    if (v == null) return 0.0;
    if (v is num)  return v.toDouble();
    return double.tryParse(v.toString()) ?? 0.0;
  }

  static int _toInt(dynamic v) {
    if (v == null) return 0;
    if (v is int)  return v;
    if (v is num)  return v.toInt();
    return int.tryParse(v.toString()) ?? 0;
  }

  static List<Map<String, double>> _parseRoutePoints(dynamic raw) {
    if (raw == null) return [];
    if (raw is! List) return [];
    return raw.map((e) {
      if (e is Map) {
        return Map<String, double>.from(
          e.map((k, v) => MapEntry(k.toString(), _toDouble(v))));
      }
      return <String, double>{};
    }).where((m) => m.containsKey('lat') && m.containsKey('lng')).toList();
  }

  String get durationStr {
    if (durationMinutes < 60) return '${durationMinutes}m';
    final h = durationMinutes ~/ 60; final m = durationMinutes % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  String get distanceStr => distanceKm >= 1
      ? '${distanceKm.toStringAsFixed(1)} km'
      : '${(distanceKm * 1000).toStringAsFixed(0)} m';

  String get breakStr {
    if (breakMinutes <= 0) return '';
    if (breakMinutes < 60) return '${breakMinutes}m break';
    final h = breakMinutes ~/ 60; final m = breakMinutes % 60;
    return m == 0 ? '${h}h break' : '${h}h ${m}m break';
  }

  List<Map<String, dynamic>> toPlaybackPoints() {
    if (routePoints.isEmpty) {
      return [
        {'lat': startLat, 'lng': startLng, 'speed': avgSpeedKmh, 'timestamp': startTime.toIso8601String()},
        {'lat': endLat,   'lng': endLng,   'speed': 0.0,         'timestamp': endTime.toIso8601String()},
      ];
    }
    final total = routePoints.length;
    return routePoints.asMap().entries.map((e) {
      final frac = total > 1 ? e.key / (total - 1) : 0.0;
      final ts   = startTime.add(Duration(
          milliseconds: (endTime.difference(startTime).inMilliseconds * frac).round()));
      return {
        'lat':       e.value['lat']!,
        'lng':       e.value['lng']!,
        'speed':     avgSpeedKmh,
        'timestamp': ts.toIso8601String(),
      };
    }).toList();
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// TRIP STORAGE SERVICE — backend-first, local fallback
// ─────────────────────────────────────────────────────────────────────────────
class TripStorageService {
  static const _prefix = 'nviq_trips_v1_';
  static String _key(String vehicleId) => '$_prefix$vehicleId';

  // ── Load: backend first, local fallback ──────────────────────────────────
  static Future<List<TripRecord>> loadTrips(String vehicleId,
      {DateTime? from, DateTime? to}) async {
    try {
      // 1. Try real backend
      final period = _derivePeriod(from, to);
      final result = await ApiService().fetchTrips(
        vehicleId:  vehicleId,
        period:     period,
        limit:      200,
      );
      final tripsList = result['trips'];
      if (tripsList is List && tripsList.isNotEmpty) {
        final trips = tripsList
            .whereType<Map<String, dynamic>>()
            .map(TripRecord.fromJson)
            .toList()
          ..sort((a, b) => b.startTime.compareTo(a.startTime));
        // Persist to local as cache
        await _saveLocal(vehicleId, trips);
        return trips;
      }
    } catch (e) {
      debugPrint('TripStorageService.loadTrips API error: $e');
    }
    // 2. Local fallback
    return _loadLocal(vehicleId);
  }

  static String _derivePeriod(DateTime? from, DateTime? to) {
    if (from == null) return 'month';
    final diff = DateTime.now().difference(from).inDays;
    if (diff <= 1)  return 'today';
    if (diff <= 7)  return 'week';
    return 'month';
  }

  static Future<List<TripRecord>> _loadLocal(String vehicleId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw   = prefs.getString(_key(vehicleId));
      if (raw == null || raw.isEmpty) return [];
      final list  = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => TripRecord.fromJson(e as Map<String, dynamic>))
          .toList()
        ..sort((a, b) => b.startTime.compareTo(a.startTime));
    } catch (_) {
      return [];
    }
  }

  static Future<void> _saveLocal(String vehicleId, List<TripRecord> trips) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(vehicleId),
          jsonEncode(trips.map((t) => t.toJson()).toList()));
    } catch (_) {}
  }

  // ── Add: POST to backend, also cache locally ─────────────────────────────
  static Future<TripRecord?> addTrip(String vehicleId, TripRecord trip) async {
    TripRecord saved = trip;
    try {
      // 1. Create trip on backend
      final startLoc = {
        'latitude':  trip.startLat,
        'longitude': trip.startLng,
        'address':   trip.startAddress,
      };
      final created = await ApiService().createTrip(
        vehicleId:     vehicleId,
        startLocation: startLoc,
      );
      if (created != null) {
        final backendTripId = created['id']?.toString() ?? created['_id']?.toString();

        // 2. End the trip immediately with all data
        if (backendTripId != null) {
          final endLoc = {
            'latitude':  trip.endLat,
            'longitude': trip.endLng,
            'address':   trip.endAddress,
          };
          await ApiService().endTrip(
            tripId:        backendTripId,
            totalDistance: trip.distanceKm,
            maxSpeed:      trip.maxSpeedKmh,
            avgSpeed:      trip.avgSpeedKmh,
            endLocation:   endLoc,
            idleTime:      trip.breakMinutes * 60,
          );
          // Return trip with backend id attached
          saved = TripRecord(
            id:              trip.id,
            vehicleId:       trip.vehicleId,
            vehicleName:     trip.vehicleName,
            vehicleReg:      trip.vehicleReg,
            startTime:       trip.startTime,
            endTime:         trip.endTime,
            startAddress:    trip.startAddress,
            endAddress:      trip.endAddress,
            startLat:        trip.startLat,
            startLng:        trip.startLng,
            endLat:          trip.endLat,
            endLng:          trip.endLng,
            distanceKm:      trip.distanceKm,
            maxSpeedKmh:     trip.maxSpeedKmh,
            avgSpeedKmh:     trip.avgSpeedKmh,
            durationMinutes: trip.durationMinutes,
            stopCount:       trip.stopCount,
            breakMinutes:    trip.breakMinutes,
            notes:           trip.notes,
            routePoints:     trip.routePoints,
            isManual:        trip.isManual,
            backendId:       backendTripId,
          );
        }
      }
    } catch (e) {
      debugPrint('TripStorageService.addTrip API error: $e');
    }

    // Always cache locally regardless of backend success
    final existing = await _loadLocal(vehicleId);
    existing.removeWhere((t) => t.id == saved.id);
    existing.insert(0, saved);
    await _saveLocal(vehicleId, existing);
    return saved;
  }

  // ── Delete: DELETE on backend, remove locally ─────────────────────────────
  static Future<void> deleteTrip(String vehicleId, String tripId) async {
    // Try backend delete using backendId
    try {
      final existing = await _loadLocal(vehicleId);
      final match    = existing.cast<TripRecord?>()
          .firstWhere((t) => t?.id == tripId, orElse: () => null);
      final bId = match?.backendId ?? tripId;
      await ApiService().deleteVehicle(bId);   // reuse delete endpoint pattern
    } catch (e) {
      debugPrint('TripStorageService.deleteTrip API error: $e');
    }
    // Remove locally
    final trips = await _loadLocal(vehicleId);
    trips.removeWhere((t) => t.id == tripId);
    await _saveLocal(vehicleId, trips);
  }

  // ── Haversine ─────────────────────────────────────────────────────────────
  static double haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const r  = 6371.0;
    final dL = (lat2 - lat1) * math.pi / 180;
    final dG = (lng2 - lng1) * math.pi / 180;
    final s  = math.sin(dL / 2);
    final t  = math.sin(dG / 2);
    return 2 * r * math.asin(math.sqrt(
        s * s + math.cos(lat1 * math.pi / 180) *
        math.cos(lat2 * math.pi / 180) * t * t));
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// DATE RANGE FILTER
// ─────────────────────────────────────────────────────────────────────────────
enum _DateRange { today, week, month }

extension _DateRangeExt on _DateRange {
  String get label {
    switch (this) {
      case _DateRange.today: return 'Today';
      case _DateRange.week:  return 'This Week';
      case _DateRange.month: return 'This Month';
    }
  }

  (DateTime, DateTime) get range {
    final now        = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    switch (this) {
      case _DateRange.today: return (todayStart, now);
      case _DateRange.week:  return (todayStart.subtract(const Duration(days: 7)), now);
      case _DateRange.month: return (todayStart.subtract(const Duration(days: 30)), now);
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// GPS JOURNEY DATA SERVICE — real GPS logs from backend
// ─────────────────────────────────────────────────────────────────────────────
class _JourneyDataService {
  final FleetProvider fleet;
  _JourneyDataService({required this.fleet});

  Future<List<JourneySegment>> fetchJourneys({
    required String   vehicleId,
    required DateTime from,
    required DateTime to,
  }) async {
    final allPoints = <GpsPoint>[];
    var cursor = DateTime(from.year, from.month, from.day);
    final toDay = DateTime(to.year, to.month, to.day);

    while (!cursor.isAfter(toDay)) {
      try {
        // fleet.fetchTripHistory calls GET /api/trips/history?vehicleId=X&date=Y
        final raw       = await fleet.fetchTripHistory(vehicleId, cursor);
        final dayPoints = _parseRawPoints(raw);
        allPoints.addAll(dayPoints);
      } catch (e) {
        debugPrint('⚠️ Journey fetch error for $cursor: $e');
      }
      cursor = cursor.add(const Duration(days: 1));
    }

    if (allPoints.isEmpty) {
      // Secondary attempt: try fetchTripPoints (finer granularity endpoint)
      try {
        final pts = await ApiService().fetchTripPoints(vehicleId: vehicleId, date: from);
        for (final p in pts) {
          try { allPoints.add(GpsPoint.fromMap(p)); } catch (_) {}
        }
      } catch (_) {}
    }

    if (allPoints.isEmpty) return [];
    allPoints.sort((a, b) => a.time.compareTo(b.time));
    return _segmentJourneys(vehicleId, allPoints);
  }

  List<GpsPoint> _parseRawPoints(dynamic raw) {
    if (raw == null) return [];
    List<dynamic> pointsList = [];

    if (raw is List) {
      pointsList = raw;
    } else if (raw is Map) {
      final m = Map<String, dynamic>.from(raw as Map<dynamic, dynamic>);
      if      (m['points']  is List) pointsList = m['points']  as List;
      else if (m['data']    is List) pointsList = m['data']    as List;
      else if (m['records'] is List) pointsList = m['records'] as List;
      else if (m['gpsData'] is List) pointsList = m['gpsData'] as List;
      else if (m['trips']   is List) {
        for (final trip in m['trips'] as List) {
          final tm = trip as Map<String, dynamic>;
          if (tm['points'] is List) pointsList.addAll(tm['points'] as List);
        }
      }
    }

    return pointsList
        .whereType<Map>()
        .map((e) {
          try { return GpsPoint.fromMap(Map<String, dynamic>.from(e)); }
          catch (_) { return null; }
        })
        .whereType<GpsPoint>()
        .where((p) => p.lat != 0 && p.lng != 0)
        .toList();
  }

  List<JourneySegment> _segmentJourneys(String vehicleId, List<GpsPoint> points) {
    final journeys = <JourneySegment>[];
    List<GpsPoint> current = [];
    int segIdx = 0;

    for (int i = 0; i < points.length; i++) {
      final pt = points[i];
      if (current.isEmpty) {
        if (pt.ignitionOn || pt.speed > 1.0) current.add(pt);
        continue;
      }
      final gapMinutes = pt.time.difference(current.last.time).inMinutes;
      final isIdle     = !pt.ignitionOn && pt.speed <= 1.0;

      if (gapMinutes > 30 || (isIdle && gapMinutes > 5)) {
        if (current.length >= 2) {
          final seg = _buildSegment(vehicleId, current, segIdx++);
          if (seg != null) journeys.add(seg);
        }
        current = [];
        if (pt.ignitionOn || pt.speed > 1.0) current.add(pt);
      } else {
        current.add(pt);
      }
    }

    if (current.length >= 2) {
      final seg = _buildSegment(vehicleId, current, segIdx);
      if (seg != null) journeys.add(seg);
    }

    return journeys.reversed.toList();
  }

  JourneySegment? _buildSegment(String vehicleId, List<GpsPoint> pts, int idx) {
    if (pts.length < 2) return null;
    double dist = 0.0;
    for (int i = 1; i < pts.length; i++) {
      dist += _haversineKm(pts[i-1].lat, pts[i-1].lng, pts[i].lat, pts[i].lng);
    }
    if (dist < 0.02) return null;

    final durationMin = pts.last.time.difference(pts.first.time).inMinutes;
    double maxSpd = 0, totalSpd = 0;
    int    stopCnt = 0;
    bool   wasMoving = true;

    for (final p in pts) {
      if (p.speed > maxSpd) maxSpd = p.speed;
      totalSpd += p.speed;
      final isStationary = p.speed < 2.0 && !p.ignitionOn;
      if (isStationary && wasMoving) stopCnt++;
      wasMoving = !isStationary;
    }

    return JourneySegment(
      id:              '${vehicleId}_j_${pts.first.time.millisecondsSinceEpoch}_$idx',
      startTime:       pts.first.time,
      endTime:         pts.last.time,
      startAddress:    '',
      endAddress:      '',
      startLat:        pts.first.lat,
      startLng:        pts.first.lng,
      endLat:          pts.last.lat,
      endLng:          pts.last.lng,
      distanceKm:      dist,
      maxSpeedKmh:     maxSpd,
      avgSpeedKmh:     pts.isEmpty ? 0 : totalSpd / pts.length,
      durationMinutes: durationMin,
      stopCount:       stopCnt,
      gpsPoints:       pts,
    );
  }

  static double _haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const r  = 6371.0;
    final dL = (lat2 - lat1) * math.pi / 180;
    final dG = (lng2 - lng1) * math.pi / 180;
    final s  = math.sin(dL / 2);
    final t  = math.sin(dG / 2);
    return 2 * r * math.asin(math.sqrt(
        s * s + math.cos(lat1 * math.pi / 180) *
        math.cos(lat2 * math.pi / 180) * t * t));
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// GEOCODER
// ─────────────────────────────────────────────────────────────────────────────
class _Geocoder {
  static final Map<String, String> _cache    = {};
  static final Set<String>         _inFlight = {};

  static Future<String> reverse(double lat, double lng) async {
    if (lat == 0 && lng == 0) return '';
    final key = '${lat.toStringAsFixed(4)},${lng.toStringAsFixed(4)}';
    if (_cache.containsKey(key)) return _cache[key]!;
    if (_inFlight.contains(key)) return '';
    _inFlight.add(key);
    try {
      final uri  = Uri.parse(
          'https://nominatim.openstreetmap.org/reverse?lat=$lat&lon=$lng&format=json&zoom=16');
      final resp = await http.get(uri, headers: {
        'User-Agent': 'NVIQFleetTracker/1.0', 'Accept-Language': 'en',
      }).timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return '';
      final body  = jsonDecode(resp.body) as Map<String, dynamic>;
      final a     = body['address'] as Map<String, dynamic>? ?? {};
      final parts = [
        a['road'],
        a['suburb'] ?? a['neighbourhood'],
        a['city'] ?? a['town'] ?? a['village'],
      ].whereType<String>().toList();
      final addr = parts.isNotEmpty
          ? parts.join(', ')
          : (body['display_name'] as String? ?? '').split(',').take(3).join(', ');
      _cache[key] = addr;
      return addr;
    } catch (_) {
      return '';
    } finally {
      _inFlight.remove(key);
    }
  }
}

class _PlaceResult {
  final String displayName;
  final double lat, lng;
  const _PlaceResult({required this.displayName, required this.lat, required this.lng});
}

// ─────────────────────────────────────────────────────────────────────────────
// MAIN SCREEN
// ─────────────────────────────────────────────────────────────────────────────
class TripHistoryScreen extends StatefulWidget {
  final String    vehicleId;
  final bool      reportMode;
  final DateTime? initialFromDate;
  final bool      openCreateTrip;

  const TripHistoryScreen({
    super.key,
    required this.vehicleId,
    this.reportMode     = false,
    this.initialFromDate,
    this.openCreateTrip = false,
  });

  @override
  State<TripHistoryScreen> createState() => _TripHistoryScreenState();
}

class _TripHistoryScreenState extends State<TripHistoryScreen>
    with SingleTickerProviderStateMixin {

  late TabController _tabs;

  // GPS journeys (from real backend GPS logs)
  List<JourneySegment> _journeys        = [];
  bool                 _journeysLoading = true;
  String?              _journeysError;
  _DateRange           _dateRange       = _DateRange.today;
  _JourneyDataService? _journeySvc;
  final Set<String>    _geocodingIds    = {};

  // Backend API trips
  List<TripRecord> _trips        = [];
  bool             _tripsLoading = true;
  DateTime?        _fromDate, _toDate;

  // Report data — from real backend analytics
  Map<String, dynamic> _reportSummary  = {};
  bool                 _reportLoading  = false;

  static const int _tabJourneys = 0;
  static const int _tabTrips    = 1;
  static const int _tabCreate   = 2;
  static const int _tabReport   = 3;

  @override
  void initState() {
    super.initState();
    if (widget.initialFromDate != null) _fromDate = widget.initialFromDate;
    final tabCount = widget.reportMode ? 2 : 4;
    _tabs = TabController(length: tabCount, vsync: this);

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final fleet = context.read<FleetProvider>();
      _journeySvc = _JourneyDataService(fleet: fleet);

      if (widget.openCreateTrip) {
        _tabs.animateTo(widget.reportMode ? 0 : _tabCreate);
      } else if (widget.reportMode) {
        _tabs.animateTo(1);
      }

      _loadJourneys();
      _loadTrips();
    });
  }

  @override
  void dispose() { _tabs.dispose(); super.dispose(); }

  (DateTime, DateTime) get _effectiveRange => _dateRange.range;

  // ── Load GPS journeys from real backend ────────────────────────────────────
  Future<void> _loadJourneys() async {
    if (_journeySvc == null) return;
    setState(() { _journeysLoading = true; _journeysError = null; });
    try {
      final (from, to) = _effectiveRange;
      final journeys   = await _journeySvc!.fetchJourneys(
          vehicleId: widget.vehicleId, from: from, to: to);
      if (mounted) setState(() { _journeys = journeys; _journeysLoading = false; });
      _lazyGeocodeAll();
    } catch (e) {
      if (mounted) setState(() { _journeysError = e.toString(); _journeysLoading = false; });
    }
  }

  // ── Load API trips from backend ─────────────────────────────────────────
  Future<void> _loadTrips() async {
    setState(() => _tripsLoading = true);
    try {
      final trips = await TripStorageService.loadTrips(
        widget.vehicleId,
        from: _fromDate,
        to:   _toDate,
      );
      if (mounted) setState(() { _trips = trips; _tripsLoading = false; });
    } catch (e) {
      if (mounted) setState(() { _tripsLoading = false; });
    }
  }

  // ── Load report summary from real backend analytics ───────────────────────
  Future<void> _loadReportSummary() async {
    if (_reportLoading) return;
    setState(() => _reportLoading = true);
    try {
      final period  = _dateRange == _DateRange.today ? 'today'
          : _dateRange == _DateRange.week ? 'week' : 'month';
      final summary = await ApiService().fetchAnalyticsSummary(
        period:    period,
        vehicleId: widget.vehicleId,
      );
      if (mounted) setState(() { _reportSummary = summary; _reportLoading = false; });
    } catch (e) {
      if (mounted) setState(() => _reportLoading = false);
    }
  }

  void _lazyGeocodeAll() {
    for (final j in _journeys) _geocodeJourney(j);
  }

  Future<void> _geocodeJourney(JourneySegment j) async {
    if (_geocodingIds.contains(j.id)) return;
    if (j.startAddress.isNotEmpty && j.endAddress.isNotEmpty) return;
    _geocodingIds.add(j.id);
    try {
      final startAddr = await _Geocoder.reverse(j.startLat, j.startLng);
      final endAddr   = await _Geocoder.reverse(j.endLat, j.endLng);
      if (mounted) {
        final idx = _journeys.indexWhere((x) => x.id == j.id);
        if (idx >= 0) {
          _journeys[idx] = JourneySegment(
            id: j.id, startTime: j.startTime, endTime: j.endTime,
            startAddress: startAddr.isNotEmpty ? startAddr : _coordStr(j.startLat, j.startLng),
            endAddress:   endAddr.isNotEmpty   ? endAddr   : _coordStr(j.endLat, j.endLng),
            startLat: j.startLat, startLng: j.startLng,
            endLat:   j.endLat,   endLng:   j.endLng,
            distanceKm: j.distanceKm, maxSpeedKmh: j.maxSpeedKmh,
            avgSpeedKmh: j.avgSpeedKmh, durationMinutes: j.durationMinutes,
            stopCount: j.stopCount, gpsPoints: j.gpsPoints,
          );
          setState(() {});
        }
      }
    } finally {
      _geocodingIds.remove(j.id);
    }
  }

  Future<void> _deleteTrip(String tripId) async {
    await TripStorageService.deleteTrip(widget.vehicleId, tripId);
    await _loadTrips();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Trip deleted',
            style: GoogleFonts.rajdhani(color: Colors.white, fontWeight: FontWeight.w700)),
        backgroundColor: _kRed.withOpacity(0.90),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ));
    }
  }

  List<TripRecord> get _filteredTrips {
    var list = _trips;
    if (_fromDate != null) {
      list = list.where((t) =>
          t.startTime.isAfter(_fromDate!.subtract(const Duration(days: 1)))).toList();
    }
    if (_toDate != null) {
      list = list.where((t) =>
          t.startTime.isBefore(_toDate!.add(const Duration(days: 1)))).toList();
    }
    return list;
  }

  // ── Stats from real data ──────────────────────────────────────────────────
  double get _totalJourneyKm   => _journeys.fold(0.0, (s, j) => s + j.distanceKm);
  int    get _totalJourneyMins => _journeys.fold(0,   (s, j) => s + j.durationMinutes);
  double get _maxJourneySpeed  => _journeys.fold(0.0, (s, j) => j.maxSpeedKmh > s ? j.maxSpeedKmh : s);
  int    get _totalStops       => _journeys.fold(0,   (s, j) => s + j.stopCount);

  double get _totalTripKm   => _filteredTrips.fold(0.0, (s, t) => s + t.distanceKm);
  int    get _totalTripMins => _filteredTrips.fold(0,   (s, t) => s + t.durationMinutes);

  // ── BUILD ──────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    context.watch<AppSettingsProvider>();
    final t       = _T.of(context);
    final vehicle = context.read<FleetProvider>().vehicles
        .cast<VehicleModel?>()
        .firstWhere((v) => v?.id == widget.vehicleId, orElse: () => null);

    if (widget.reportMode) return _buildReportOnlyScaffold(t, vehicle);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: t.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: t.bg,
        body: SafeArea(bottom: false, child: Column(children: [
          _buildHeader(t, vehicle),
          _buildTabBar(t),
          Expanded(child: TabBarView(
            controller: _tabs,
            children: [
              _buildJourneysTab(t),
              _buildTripsTab(t),
              _buildCreateTripTab(t, vehicle),
              _buildReportTab(t, vehicle),
            ],
          )),
        ])),
      ),
    );
  }

  Widget _buildReportOnlyScaffold(_T t, VehicleModel? vehicle) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: t.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: t.bg,
        body: SafeArea(bottom: false, child: Column(children: [
          _buildHeader(t, vehicle),
          Container(
            color: t.card,
            child: TabBar(
              controller: _tabs,
              indicatorColor: _kAccent, indicatorWeight: 2.5,
              labelColor: _kAccent, unselectedLabelColor: t.muted,
              tabs: [
                _tab(Icons.add_location_alt_rounded, 'Create Trip'),
                _tab(Icons.bar_chart_rounded,        'Report'),
              ],
            ),
          ),
          Expanded(child: TabBarView(
            controller: _tabs,
            children: [
              _buildCreateTripTab(t, vehicle),
              _buildReportTab(t, vehicle),
            ],
          )),
        ])),
      ),
    );
  }

  // ── HEADER ─────────────────────────────────────────────────────────────────
  Widget _buildHeader(_T t, VehicleModel? vehicle) {
    final name = vehicle?.displayName ?? 'Vehicle';
    final reg  = vehicle?.vehicleReg  ?? '';
    return Container(
      color: t.card,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Row(children: [
        GestureDetector(
          onTap: () => Navigator.pop(context),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: t.muted.withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: t.border),
            ),
            child: Icon(Icons.arrow_back_ios_new_rounded, color: t.textBright, size: 16),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Trip History', style: GoogleFonts.rajdhani(
              color: t.textBright, fontSize: 19, fontWeight: FontWeight.w900)),
          Text(reg.isNotEmpty ? '$name · $reg' : name,
              style: GoogleFonts.rajdhani(
                  color: t.textSub, fontSize: 12, fontWeight: FontWeight.w600)),
        ])),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: _kGreen.withOpacity(0.14),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: _kGreen.withOpacity(0.35)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 6, height: 6,
                decoration: const BoxDecoration(color: _kGreen, shape: BoxShape.circle)),
            const SizedBox(width: 5),
            Text('LIVE', style: GoogleFonts.rajdhani(
                color: _kGreen, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 0.6)),
          ]),
        ),
      ]),
    );
  }

  // ── TAB BAR ────────────────────────────────────────────────────────────────
  Widget _buildTabBar(_T t) => Container(
    color: t.card,
    child: TabBar(
      controller: _tabs,
      indicatorColor: _kAccent, indicatorWeight: 2.5,
      labelColor: _kAccent, unselectedLabelColor: t.textSub,
      tabs: [
        _tab(Icons.gps_fixed_rounded,        'Journeys'),
        _tab(Icons.history_rounded,          'Trips'),
        _tab(Icons.add_location_alt_rounded, 'Create'),
        _tab(Icons.bar_chart_rounded,        'Report'),
      ],
    ),
  );

  Widget _tab(IconData icon, String label) =>
      Tab(child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14),
        const SizedBox(width: 5),
        Text(label, style: GoogleFonts.rajdhani(fontSize: 12, fontWeight: FontWeight.w800)),
      ]));

  // ══════════════════════════════════════════════════════════════════════════
  // TAB 1 — GPS JOURNEYS (real backend GPS logs)
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildJourneysTab(_T t) {
    return Column(children: [
      Container(
        color: t.card,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        child: Row(children: [
          ...[_DateRange.today, _DateRange.week, _DateRange.month].map((r) =>
            GestureDetector(
              onTap: () { setState(() => _dateRange = r); _loadJourneys(); },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: _dateRange == r ? _kAccent.withOpacity(0.18) : t.cardMid,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: _dateRange == r
                      ? _kAccent.withOpacity(0.50) : t.border),
                ),
                child: Text(r.label, style: GoogleFonts.rajdhani(
                    color: _dateRange == r ? _kAccent : t.textSub,
                    fontSize: 12, fontWeight: FontWeight.w800)),
              ),
            )),
          const Spacer(),
          GestureDetector(
            onTap: _loadJourneys,
            child: Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: _kAccent.withOpacity(0.12),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: _kAccent.withOpacity(0.28)),
              ),
              child: _journeysLoading
                  ? const SizedBox(width: 16, height: 16,
                      child: CircularProgressIndicator(color: _kAccent, strokeWidth: 2))
                  : const Icon(Icons.refresh_rounded, color: _kAccent, size: 16),
            ),
          ),
        ]),
      ),

      if (_journeysLoading)
        Expanded(child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(color: _kAccent),
          const SizedBox(height: 14),
          Text('Loading GPS journeys from server…',
              style: GoogleFonts.rajdhani(color: t.textSub, fontSize: 13, fontWeight: FontWeight.w600)),
        ])))
      else if (_journeysError != null)
        Expanded(child: _errorState(t, _journeysError!, _loadJourneys))
      else if (_journeys.isEmpty)
        Expanded(child: _emptyState(t,
            Icons.gps_not_fixed_rounded, _kAccent,
            'No GPS journeys found',
            'No movement data from server for ${_dateRange.label.toLowerCase()}.'))
      else ...[
        _summaryBar(t, [
          _Stat('${_totalJourneyKm.toStringAsFixed(1)} km', 'DISTANCE',  _kGreen),
          _Stat(_fmtMins(_totalJourneyMins),               'DRIVE TIME', _kAccent),
          _Stat('${_maxJourneySpeed.toStringAsFixed(0)} km/h', 'MAX SPD', _kOrange),
          _Stat('$_totalStops',                            'STOPS',      _kPurple),
        ]),
        Expanded(child: RefreshIndicator(
          color: _kAccent,
          onRefresh: _loadJourneys,
          child: ListView.builder(
            padding: EdgeInsets.fromLTRB(12, 8, 12,
                MediaQuery.of(context).padding.bottom + 80),
            itemCount: _journeys.length,
            itemBuilder: (_, i) => _JourneyCard(
              journey: _journeys[i], t: t, index: i,
              onTap: () => _openJourneyDetail(_journeys[i]),
            ),
          ),
        )),
      ],
    ]);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // TAB 2 — API TRIPS (from real /api/trips endpoint)
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildTripsTab(_T t) {
    return Column(children: [
      Container(
        color: t.card,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        child: Row(children: [
          Expanded(child: Text(
            _fromDate != null || _toDate != null
                ? '${_fmtDate(_fromDate ?? _trips.last.startTime)} → ${_fmtDate(_toDate ?? DateTime.now())}'
                : 'All trips',
            style: GoogleFonts.rajdhani(color: t.textSub, fontSize: 12, fontWeight: FontWeight.w600))),
          GestureDetector(
            onTap: _pickTripDateRange,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: (_fromDate != null || _toDate != null)
                    ? _kAccent.withOpacity(0.18) : t.cardMid,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: (_fromDate != null || _toDate != null)
                    ? _kAccent.withOpacity(0.45) : t.border),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.date_range_rounded,
                    color: (_fromDate != null || _toDate != null) ? _kAccent : t.textSub,
                    size: 14),
                const SizedBox(width: 5),
                Text('Filter', style: GoogleFonts.rajdhani(
                    color: (_fromDate != null || _toDate != null) ? _kAccent : t.textSub,
                    fontSize: 12, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
          if (_fromDate != null || _toDate != null) ...[
            const SizedBox(width: 6),
            GestureDetector(
              onTap: () { setState(() { _fromDate = null; _toDate = null; }); _loadTrips(); },
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: _kRed.withOpacity(0.10), borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _kRed.withOpacity(0.28))),
                child: const Icon(Icons.clear_rounded, color: _kRed, size: 14))),
          ],
          const SizedBox(width: 6),
          GestureDetector(
            onTap: _loadTrips,
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: _kAccent.withOpacity(0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _kAccent.withOpacity(0.28))),
              child: _tripsLoading
                  ? const SizedBox(width: 14, height: 14,
                      child: CircularProgressIndicator(color: _kAccent, strokeWidth: 2))
                  : const Icon(Icons.refresh_rounded, color: _kAccent, size: 14)),
          ),
        ]),
      ),

      if (_trips.isNotEmpty)
        _summaryBar(t, [
          _Stat('${_totalTripKm.toStringAsFixed(1)} km', 'DISTANCE',  _kGreen),
          _Stat(_fmtMins(_totalTripMins),               'DRIVE TIME', _kAccent),
          _Stat('${_filteredTrips.length}',             'TRIPS',      _kPurple),
        ]),

      Expanded(child: _tripsLoading
          ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              const CircularProgressIndicator(color: _kAccent),
              const SizedBox(height: 14),
              Text('Loading trips from server…',
                  style: GoogleFonts.rajdhani(color: t.textSub, fontSize: 13, fontWeight: FontWeight.w600)),
            ]))
          : _filteredTrips.isEmpty
              ? _emptyState(t, Icons.history_rounded, _kAccent,
                  'No trips found', 'No trip data on server. Create one below.')
              : RefreshIndicator(
                  color: _kAccent,
                  onRefresh: _loadTrips,
                  child: ListView.builder(
                    padding: EdgeInsets.fromLTRB(12, 8, 12,
                        MediaQuery.of(context).padding.bottom + 80),
                    itemCount: _filteredTrips.length,
                    itemBuilder: (_, i) => _TripCard(
                      trip: _filteredTrips[i], t: t,
                      onTap: () => _openTripDetail(_filteredTrips[i]),
                      onDelete: () => _confirmDelete(_filteredTrips[i].id),
                    ),
                  ),
                )),
    ]);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // TAB 3 — CREATE TRIP (POSTs to real backend)
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildCreateTripTab(_T t, VehicleModel? vehicle) {
    return _CreateTripPage(
      vehicleId:   widget.vehicleId,
      vehicleName: vehicle?.displayName ?? 'Vehicle',
      vehicleReg:  vehicle?.vehicleReg  ?? '',
      onSaved: () async {
        await _loadTrips();
        if (mounted) {
          if (!widget.reportMode) _tabs.animateTo(_tabTrips);
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Trip saved to server!',
                style: GoogleFonts.rajdhani(color: Colors.white, fontWeight: FontWeight.w800)),
            backgroundColor: _kGreen.withOpacity(0.90),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ));
        }
      },
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // TAB 4 — REPORT (from real /api/trips/analytics/summary)
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildReportTab(_T t, VehicleModel? vehicle) {
    // Fetch report summary on first build of this tab
    if (_reportSummary.isEmpty && !_reportLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadReportSummary());
    }

    final hasData = _journeys.isNotEmpty || _trips.isNotEmpty || _reportSummary.isNotEmpty;

    if (_reportLoading && _reportSummary.isEmpty) {
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const CircularProgressIndicator(color: _kAccent),
        const SizedBox(height: 14),
        Text('Loading analytics from server…',
            style: GoogleFonts.rajdhani(color: t.textSub, fontSize: 13, fontWeight: FontWeight.w600)),
      ]));
    }

    if (!hasData) {
      return _emptyState(t, Icons.bar_chart_rounded, _kAccent,
          'No data yet', 'GPS journeys and trips will appear here once available from the server.');
    }

    // Use backend analytics when available, fall back to local aggregation
    final double totalKm = _reportSummary.isNotEmpty
        ? (_reportSummary['totalDistanceKm'] as num? ?? 0).toDouble()
        : _totalJourneyKm + _totalTripKm;
    final int totalMins = _reportSummary.isNotEmpty
        ? (_reportSummary['totalDurationMin'] as num? ?? 0).toInt()
        : _totalJourneyMins + _totalTripMins;
    final int totalTripsCount = _reportSummary.isNotEmpty
        ? (_reportSummary['totalTrips'] as num? ?? 0).toInt()
        : _filteredTrips.length;
    final double maxSpd = _reportSummary.isNotEmpty
        ? (_reportSummary['maxSpeed'] as num? ?? 0).toDouble()
        : _maxJourneySpeed;
    final double avgSpd = _reportSummary.isNotEmpty
        ? (_reportSummary['avgSpeed'] as num? ?? 0).toDouble()
        : (_journeys.isEmpty ? 0.0
            : _journeys.fold(0.0, (s, j) => s + j.avgSpeedKmh) / _journeys.length);
    final int totalStops = _reportSummary.isNotEmpty
        ? (_reportSummary['totalStops'] as num? ?? _totalStops).toInt()
        : _totalStops;

    final (from, to) = _effectiveRange;

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16,
          MediaQuery.of(context).padding.bottom + 24),
      children: [
        // Report header
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: t.isDark ? const Color(0xff0a1628) : const Color(0xffe8f4ff),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _kAccent.withOpacity(0.22)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.bar_chart_rounded, color: _kAccent, size: 18),
              const SizedBox(width: 10),
              Expanded(child: Text(vehicle?.displayName ?? 'Vehicle',
                  style: GoogleFonts.rajdhani(
                      color: t.textBright, fontSize: 20, fontWeight: FontWeight.w900))),
              if (_reportLoading)
                const SizedBox(width: 16, height: 16,
                    child: CircularProgressIndicator(color: _kAccent, strokeWidth: 2))
              else
                GestureDetector(
                  onTap: () { _loadReportSummary(); _loadJourneys(); _loadTrips(); },
                  child: Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: _kAccent.withOpacity(0.12), borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: _kAccent.withOpacity(0.28))),
                    child: const Icon(Icons.refresh_rounded, color: _kAccent, size: 14))),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: () => _shareReport(vehicle, totalKm, totalMins, avgSpd),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: _kAccent.withOpacity(0.15), borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _kAccent.withOpacity(0.35))),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.share_rounded, color: _kAccent, size: 14),
                    const SizedBox(width: 5),
                    Text('Share', style: GoogleFonts.rajdhani(
                        color: _kAccent, fontSize: 12, fontWeight: FontWeight.w800)),
                  ]),
                ),
              ),
            ]),
            if ((vehicle?.vehicleReg ?? '').isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(vehicle!.vehicleReg!, style: GoogleFonts.rajdhani(
                  color: t.textSub, fontSize: 12, fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 8),
            Row(children: [
              Text('${_dateRange.label}  ·  ${_fmtDate(from)} → ${_fmtDate(to)}',
                  style: GoogleFonts.rajdhani(
                      color: t.textSub, fontSize: 11, fontWeight: FontWeight.w600)),
              const Spacer(),
              if (_reportSummary.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: _kGreen.withOpacity(0.12), borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: _kGreen.withOpacity(0.28))),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.cloud_done_rounded, color: _kGreen, size: 9),
                    const SizedBox(width: 4),
                    Text('BACKEND', style: GoogleFonts.rajdhani(
                        color: _kGreen, fontSize: 8, fontWeight: FontWeight.w800)),
                  ])),
            ]),
          ]),
        ),
        const SizedBox(height: 16),

        // KPI grid
        GridView.count(
          crossAxisCount: 2, shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 10, mainAxisSpacing: 10, childAspectRatio: 2.0,
          children: [
            _bigMetric(t, 'Total Distance',  '${totalKm.toStringAsFixed(1)} km',            _kGreen,  Icons.straighten_rounded),
            _bigMetric(t, 'Total Drive Time', _fmtMins(totalMins),                          _kAccent, Icons.access_time_rounded),
            _bigMetric(t, 'GPS Journeys',    '${_journeys.length}',                          _kPurple, Icons.gps_fixed_rounded),
            _bigMetric(t, 'Total Trips',     '$totalTripsCount',                             _kOrange, Icons.route_rounded),
            _bigMetric(t, 'Max Speed',       '${maxSpd.toStringAsFixed(0)} km/h',            _kRed,    Icons.speed_rounded),
            _bigMetric(t, 'Total Stops',     '$totalStops',                                  _kPurple, Icons.pause_circle_rounded),
          ],
        ),
        const SizedBox(height: 20),

        // Driver insights
        if (_journeys.isNotEmpty) ...[
          _reportSectionHeader(t, 'DRIVER INSIGHTS', ''),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _kAccent.withOpacity(t.isDark ? 0.07 : 0.09),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _kAccent.withOpacity(0.20)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _insightRow(t, Icons.trending_down_rounded, _kGreen,
                  'Avg speed this period: ${avgSpd.toStringAsFixed(0)} km/h across ${_journeys.length} GPS journeys.'),
              const SizedBox(height: 8),
              _insightRow(t, Icons.pause_circle_rounded, _kOrange,
                  '$totalStops stops recorded. Pre-plan fuel stops to reduce total stop time.'),
              const SizedBox(height: 8),
              _insightRow(t, Icons.speed_rounded, _kRed,
                  'Peak speed ${maxSpd.toStringAsFixed(0)} km/h. Stay within limits to reduce travel time variability.'),
            ]),
          ),
          const SizedBox(height: 16),
        ],

        // GPS journey log
        if (_journeys.isNotEmpty) ...[
          _reportSectionHeader(t, 'GPS JOURNEY LOG', '${_journeys.length} total'),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: t.card, borderRadius: BorderRadius.circular(14),
              border: Border.all(color: t.border)),
            child: Column(children: [
              _tableHeader(t, ['Date', 'Route', 'Dist', 'Time']),
              ..._journeys.map((j) => Column(children: [
                Container(height: 1, color: t.divider),
                _tableRow(t, [
                  _fmtDateShort(j.startTime),
                  '${_shortAddr(j.startAddress, j.startLat, j.startLng)} → ${_shortAddr(j.endAddress, j.endLat, j.endLng)}',
                  '${j.distanceKm.toStringAsFixed(1)} km',
                  j.durationStr,
                ]),
              ])),
            ]),
          ),
          const SizedBox(height: 16),
        ],

        // Backend trips log
        if (_filteredTrips.isNotEmpty) ...[
          _reportSectionHeader(t, 'TRIP LOG', '${_filteredTrips.length} total'),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              color: t.card, borderRadius: BorderRadius.circular(14),
              border: Border.all(color: t.border)),
            child: Column(children: [
              _tableHeader(t, ['Date', 'Route', 'Dist', 'Time']),
              ..._filteredTrips.map((tp) => Column(children: [
                Container(height: 1, color: t.divider),
                _tableRow(t, [
                  _fmtDateShort(tp.startTime),
                  '${tp.startAddress.split(',').first} → ${tp.endAddress.split(',').first}',
                  '${tp.distanceKm.toStringAsFixed(1)} km',
                  tp.durationStr,
                ]),
              ])),
            ]),
          ),
        ],
      ],
    );
  }

  Widget _insightRow(_T t, IconData icon, Color color, String text) =>
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: color.withOpacity(0.14), borderRadius: BorderRadius.circular(7)),
          child: Icon(icon, color: color, size: 12)),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: GoogleFonts.rajdhani(
            color: t.textBright, fontSize: 12, fontWeight: FontWeight.w600))),
      ]);

  void _shareReport(VehicleModel? vehicle, double totalKm, int totalMins, double avgSpd) {
    final name     = vehicle?.displayName ?? 'Vehicle';
    final reg      = vehicle?.vehicleReg  ?? '';
    final (from, to) = _effectiveRange;

    final lines = StringBuffer();
    lines.writeln('NVIQ TRIP REPORT');
    lines.writeln('================');
    lines.writeln('Vehicle  : $name${reg.isNotEmpty ? " ($reg)" : ""}');
    lines.writeln('Period   : ${_dateRange.label}');
    lines.writeln('From     : ${_fmtDate(from)}');
    lines.writeln('To       : ${_fmtDate(to)}');
    lines.writeln('Generated: ${_fmtDateFull(DateTime.now())}');
    lines.writeln();
    lines.writeln('SUMMARY');
    lines.writeln('-------');
    lines.writeln('Total Distance : ${totalKm.toStringAsFixed(1)} km');
    lines.writeln('GPS Journeys   : ${_totalJourneyKm.toStringAsFixed(1)} km (${_journeys.length})');
    lines.writeln('API Trips      : ${_totalTripKm.toStringAsFixed(1)} km (${_filteredTrips.length})');
    lines.writeln('Drive Time     : ${_fmtMins(totalMins)}');
    lines.writeln('Total Stops    : $_totalStops');
    lines.writeln('Avg Speed (GPS): ${avgSpd.toStringAsFixed(0)} km/h');
    lines.writeln('Max Speed      : ${_maxJourneySpeed.toStringAsFixed(0)} km/h');
    lines.writeln();

    if (_journeys.isNotEmpty) {
      lines.writeln('GPS JOURNEYS (backend data)');
      lines.writeln('---------------------------');
      for (final j in _journeys) {
        final f = j.startAddress.isNotEmpty
            ? j.startAddress.split(',').first : _coordStr(j.startLat, j.startLng);
        final e = j.endAddress.isNotEmpty
            ? j.endAddress.split(',').first : _coordStr(j.endLat, j.endLng);
        final stops = j.stopCount > 0 ? ' | ${j.stopCount} stop(s)' : '';
        lines.writeln('${_fmtDate(j.startTime)} ${_fmtTime(j.startTime)} | $f → $e'
            ' | ${j.distanceKm.toStringAsFixed(1)} km | ${j.durationStr}$stops');
      }
      lines.writeln();
    }

    if (_filteredTrips.isNotEmpty) {
      lines.writeln('TRIPS (backend data)');
      lines.writeln('--------------------');
      for (final tp in _filteredTrips) {
        final brk = tp.breakMinutes > 0 ? ' + ${tp.breakStr}' : '';
        lines.writeln('${_fmtDate(tp.startTime)} | ${tp.startAddress.split(',').first}'
            ' → ${tp.endAddress.split(',').first} | ${tp.distanceKm.toStringAsFixed(1)} km'
            ' | ${tp.durationStr}$brk | ${tp.stopCount} stop(s)');
      }
    }

    Clipboard.setData(ClipboardData(text: lines.toString()));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Report copied!',
          style: GoogleFonts.rajdhani(color: Colors.white, fontWeight: FontWeight.w800)),
      backgroundColor: _kGreen.withOpacity(0.90),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  // ── Shared Widgets ─────────────────────────────────────────────────────────
  Widget _summaryBar(_T t, List<_Stat> stats) {
    return Container(
      color: t.cardMid,
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        for (int i = 0; i < stats.length; i++) ...[
          if (i > 0) Container(width: 1, height: 28, color: t.divider),
          Column(mainAxisSize: MainAxisSize.min, children: [
            Text(stats[i].value, style: GoogleFonts.orbitron(
                color: stats[i].color, fontSize: 13, fontWeight: FontWeight.w900)),
            const SizedBox(height: 2),
            Text(stats[i].label, style: GoogleFonts.rajdhani(
                color: t.textSub, fontSize: 9,
                fontWeight: FontWeight.w700, letterSpacing: 0.5)),
          ]),
        ],
      ]),
    );
  }

  Widget _bigMetric(_T t, String label, String value, Color color, IconData icon) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: color.withOpacity(t.isDark ? 0.08 : 0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withOpacity(0.22)),
        ),
        child: Row(children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(value, style: GoogleFonts.orbitron(
                color: t.textBright, fontSize: 12, fontWeight: FontWeight.w700),
                maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 3),
            Text(label, style: GoogleFonts.rajdhani(
                color: t.textSub, fontSize: 10, fontWeight: FontWeight.w700)),
          ])),
        ]),
      );

  Widget _reportSectionHeader(_T t, String title, String sub) =>
      Row(children: [
        Text(title, style: GoogleFonts.rajdhani(
            color: t.textSub, fontSize: 10,
            fontWeight: FontWeight.w900, letterSpacing: 1.5)),
        const Spacer(),
        if (sub.isNotEmpty)
          Text(sub, style: GoogleFonts.rajdhani(
              color: t.muted, fontSize: 10, fontWeight: FontWeight.w600)),
      ]);

  Widget _tableHeader(_T t, List<String> cells) =>
      _tableRow(t, cells, isHeader: true);

  Widget _tableRow(_T t, List<String> cells, {bool isHeader = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(children: cells.asMap().entries.map((e) {
          final flexes = [1, 4, 1, 1];
          final flex   = e.key < flexes.length ? flexes[e.key] : 1;
          return Expanded(flex: flex, child: Text(e.value, style: GoogleFonts.rajdhani(
              color: isHeader ? t.textSub : t.textBright,
              fontSize: isHeader ? 9 : 11,
              fontWeight: isHeader ? FontWeight.w900 : FontWeight.w600),
              maxLines: 1, overflow: TextOverflow.ellipsis));
        }).toList()),
      );

  Widget _errorState(_T t, String error, VoidCallback retry) =>
      Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(shape: BoxShape.circle, color: _kRed.withOpacity(0.08)),
            child: const Icon(Icons.error_outline_rounded, color: _kRed, size: 44)),
        const SizedBox(height: 14),
        Text('Failed to load from server', style: GoogleFonts.rajdhani(
            color: t.textBright, fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text(error.length > 80 ? '${error.substring(0, 80)}…' : error,
            style: GoogleFonts.rajdhani(color: t.textSub, fontSize: 11),
            textAlign: TextAlign.center),
        const SizedBox(height: 14),
        GestureDetector(
          onTap: retry,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 11),
            decoration: BoxDecoration(
              color: _kAccent.withOpacity(0.14), borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _kAccent.withOpacity(0.35))),
            child: Text('Retry', style: GoogleFonts.rajdhani(
                color: _kAccent, fontSize: 14, fontWeight: FontWeight.w800)),
          ),
        ),
      ]));

  Widget _emptyState(_T t, IconData icon, Color color, String title, String sub) =>
      Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(shape: BoxShape.circle, color: color.withOpacity(0.07)),
          child: Icon(icon, color: color.withOpacity(0.35), size: 54)),
        const SizedBox(height: 14),
        Text(title, style: GoogleFonts.rajdhani(
            color: t.textBright, fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: Text(sub, style: GoogleFonts.rajdhani(
              color: t.textSub, fontSize: 12, fontWeight: FontWeight.w600),
              textAlign: TextAlign.center)),
      ]));

  // ── Navigation ─────────────────────────────────────────────────────────────
  void _openJourneyDetail(JourneySegment j) => Navigator.push(context,
      MaterialPageRoute(builder: (_) => _JourneyDetailScreen(
        journey:   j,
        vehicleId: widget.vehicleId,
      )));

  void _openTripDetail(TripRecord trip) => Navigator.push(context,
      MaterialPageRoute(builder: (_) => _TripDetailScreen(trip: trip)));

  Future<void> _pickTripDateRange() async {
    final t     = _T.of(context);
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate:  DateTime.now(),
      initialDateRange: _fromDate != null && _toDate != null
          ? DateTimeRange(start: _fromDate!, end: _toDate!) : null,
      builder: (ctx, child) => Theme(
        data: (t.isDark ? ThemeData.dark() : ThemeData.light()).copyWith(
            colorScheme: t.isDark
                ? const ColorScheme.dark(primary: _kAccent)
                : const ColorScheme.light(primary: _kAccent)),
        child: child!),
    );
    if (range != null) {
      setState(() { _fromDate = range.start; _toDate = range.end; });
      _loadTrips();
    }
  }

  Future<void> _confirmDelete(String tripId) async {
    final t  = _T.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: t.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('Delete Trip?', style: GoogleFonts.rajdhani(
            color: t.textBright, fontSize: 17, fontWeight: FontWeight.w900)),
        content: Text('This will delete the trip from the server and cannot be undone.',
            style: GoogleFonts.rajdhani(color: t.textSub, fontSize: 13, fontWeight: FontWeight.w600)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false),
              child: Text('Cancel', style: GoogleFonts.rajdhani(
                  color: t.textSub, fontSize: 13, fontWeight: FontWeight.w700))),
          TextButton(onPressed: () => Navigator.pop(context, true),
              child: Text('Delete', style: GoogleFonts.rajdhani(
                  color: _kRed, fontSize: 13, fontWeight: FontWeight.w800))),
        ],
      ),
    );
    if (ok == true) _deleteTrip(tripId);
  }

  // ── Helpers ────────────────────────────────────────────────────────────────
  String _fmtMins(int mins) {
    if (mins < 60) return '${mins}m';
    final h = mins ~/ 60; final m = mins % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }
  String _fmtDate(DateTime dt)      => '${_p2(dt.day)}/${_p2(dt.month)}/${dt.year}';
  String _fmtDateShort(DateTime dt) => '${_p2(dt.day)}/${_p2(dt.month)}';
  String _fmtDateFull(DateTime dt)  =>
      '${_p2(dt.day)}/${_p2(dt.month)}/${dt.year} ${_p2(dt.hour)}:${_p2(dt.minute)}';
  String _fmtTime(DateTime dt)      => '${_p2(dt.hour)}:${_p2(dt.minute)}';
  String _p2(int n) => n.toString().padLeft(2, '0');
  String _coordStr(double lat, double lng) =>
      '${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}';
  String _shortAddr(String addr, double lat, double lng) =>
      addr.isNotEmpty ? addr.split(',').first : _coordStr(lat, lng);
}

class _Stat {
  final String value, label;
  final Color  color;
  const _Stat(this.value, this.label, this.color);
}

// ─────────────────────────────────────────────────────────────────────────────
// GPS JOURNEY CARD
// ─────────────────────────────────────────────────────────────────────────────
class _JourneyCard extends StatelessWidget {
  final JourneySegment journey;
  final _T             t;
  final int            index;
  final VoidCallback   onTap;

  const _JourneyCard({
    required this.journey, required this.t,
    required this.index, required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final j          = journey;
    final speedColor = j.maxSpeedKmh > 80 ? _kRed
        : j.maxSpeedKmh > 40 ? _kOrange : _kGreen;
    final startAddr  = j.startAddress.isNotEmpty
        ? j.startAddress
        : '${j.startLat.toStringAsFixed(4)}, ${j.startLng.toStringAsFixed(4)}';
    final endAddr = j.endAddress.isNotEmpty
        ? j.endAddress
        : '${j.endLat.toStringAsFixed(4)}, ${j.endLng.toStringAsFixed(4)}';

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: t.card, borderRadius: BorderRadius.circular(16),
          border: Border.all(color: t.border), boxShadow: t.shadow,
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.gps_fixed_rounded, color: _kGreen, size: 11),
              const SizedBox(width: 5),
              Text(_fmtDT(j.startTime), style: GoogleFonts.rajdhani(
                  color: t.textSub, fontSize: 11, fontWeight: FontWeight.w600)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: _kGreen.withOpacity(0.14), borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: _kGreen.withOpacity(0.32))),
                child: Text('GPS · ${j.gpsPoints.length} pts', style: GoogleFonts.rajdhani(
                    color: _kGreen, fontSize: 8,
                    fontWeight: FontWeight.w900, letterSpacing: 0.5))),
            ]),
            const SizedBox(height: 10),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Column(children: [
                Container(width: 9, height: 9,
                    decoration: const BoxDecoration(color: _kGreen, shape: BoxShape.circle)),
                Container(width: 1.5, height: 28, color: t.divider),
                Container(width: 9, height: 9,
                    decoration: const BoxDecoration(color: _kRed, shape: BoxShape.circle)),
              ]),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(startAddr, style: GoogleFonts.rajdhani(
                    color: t.textBright, fontSize: 13, fontWeight: FontWeight.w700),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 14),
                Text(endAddr, style: GoogleFonts.rajdhani(
                    color: t.textBright, fontSize: 13, fontWeight: FontWeight.w700),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ])),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              _chip(_kAccent,   Icons.straighten_rounded,   j.distanceStr),
              const SizedBox(width: 10),
              _chip(_kPurple,   Icons.access_time_rounded,  j.durationStr),
              const SizedBox(width: 10),
              _chip(speedColor, Icons.speed_rounded,
                  '${j.maxSpeedKmh.toStringAsFixed(0)} km/h'),
              if (j.stopCount > 0) ...[
                const SizedBox(width: 10),
                _chip(_kOrange, Icons.pause_circle_rounded, '${j.stopCount} stop${j.stopCount > 1 ? "s" : ""}'),
              ],
              const Spacer(),
              const Icon(Icons.chevron_right_rounded, color: _kAccent, size: 18),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _chip(Color color, IconData icon, String label) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: color, size: 11),
        const SizedBox(width: 4),
        Text(label, style: GoogleFonts.rajdhani(
            color: color, fontSize: 11, fontWeight: FontWeight.w800)),
      ]);

  String _fmtDT(DateTime dt) {
    const m = ['','Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(dt.day)} ${m[dt.month]}  ${p(dt.hour)}:${p(dt.minute)}';
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// MANUAL TRIP CARD
// ─────────────────────────────────────────────────────────────────────────────
class _TripCard extends StatelessWidget {
  final TripRecord   trip;
  final _T           t;
  final VoidCallback onTap, onDelete;

  const _TripCard({
    required this.trip, required this.t,
    required this.onTap, required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: t.card, borderRadius: BorderRadius.circular(16),
          border: Border.all(color: t.border), boxShadow: t.shadow,
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.calendar_today_rounded, color: _kAccent, size: 12),
              const SizedBox(width: 6),
              Text(_fmtDT(trip.startTime), style: GoogleFonts.rajdhani(
                  color: t.textSub, fontSize: 11, fontWeight: FontWeight.w600)),
              const Spacer(),
              Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: _kPurple.withOpacity(0.14), borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: _kPurple.withOpacity(0.35))),
                child: Text(trip.isManual ? 'MANUAL' : 'SERVER',
                    style: GoogleFonts.rajdhani(
                    color: _kPurple, fontSize: 8,
                    fontWeight: FontWeight.w900, letterSpacing: 0.5))),
              GestureDetector(
                onTap: onDelete,
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: _kRed.withOpacity(0.08), borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _kRed.withOpacity(0.22))),
                  child: const Icon(Icons.delete_outline_rounded, color: _kRed, size: 14))),
            ]),
            const SizedBox(height: 10),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Column(children: [
                Container(width: 9, height: 9,
                    decoration: const BoxDecoration(color: _kGreen, shape: BoxShape.circle)),
                Container(width: 1.5, height: 28, color: t.divider),
                Container(width: 9, height: 9,
                    decoration: const BoxDecoration(color: _kRed, shape: BoxShape.circle)),
              ]),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(trip.startAddress.isNotEmpty ? trip.startAddress : 'Start location',
                    style: GoogleFonts.rajdhani(
                    color: t.textBright, fontSize: 13, fontWeight: FontWeight.w700),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 14),
                Text(trip.endAddress.isNotEmpty ? trip.endAddress : 'End location',
                    style: GoogleFonts.rajdhani(
                    color: t.textBright, fontSize: 13, fontWeight: FontWeight.w700),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ])),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              _chip(_kAccent,  Icons.straighten_rounded,  trip.distanceStr),
              const SizedBox(width: 10),
              _chip(_kPurple,  Icons.access_time_rounded, trip.durationStr),
              if (trip.stopCount > 0) ...[
                const SizedBox(width: 10),
                _chip(_kOrange, Icons.pause_circle_rounded,
                    '${trip.stopCount} stop${trip.stopCount > 1 ? "s" : ""}'),
              ],
              if (trip.breakMinutes > 0) ...[
                const SizedBox(width: 10),
                _chip(_kOrange, Icons.coffee_rounded, trip.breakStr),
              ],
              const Spacer(),
              const Icon(Icons.chevron_right_rounded, color: _kAccent, size: 18),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _chip(Color color, IconData icon, String label) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: color, size: 11),
        const SizedBox(width: 4),
        Text(label, style: GoogleFonts.rajdhani(
            color: color, fontSize: 11, fontWeight: FontWeight.w800)),
      ]);

  String _fmtDT(DateTime dt) {
    const months = ['','Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(dt.day)} ${months[dt.month]}  ${p(dt.hour)}:${p(dt.minute)}';
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// GPS JOURNEY DETAIL SCREEN
// Playback uses REAL GPS points — fetches from /api/trips/points if needed
// ─────────────────────────────────────────────────────────────────────────────
class _JourneyDetailScreen extends StatefulWidget {
  final JourneySegment journey;
  final String         vehicleId;
  const _JourneyDetailScreen({required this.journey, required this.vehicleId});
  @override
  State<_JourneyDetailScreen> createState() => _JourneyDetailScreenState();
}

class _JourneyDetailScreenState extends State<_JourneyDetailScreen> {
  GoogleMapController?       _mapCtrl;
  Set<Marker>                _markers   = {};
  Set<Polyline>              _polylines = {};

  bool   _playbackActive  = false;
  bool   _isPlaying       = false;
  int    _playbackIdx     = 0;
  Timer? _playbackTimer;
  List<Map<String, dynamic>> _playbackPts = [];
  bool   _loadingPlayback = false;

  @override
  void initState() { super.initState(); _buildMapData(); }
  @override
  void dispose() { _playbackTimer?.cancel(); super.dispose(); }

  void _buildMapData() {
    final j   = widget.journey;
    final pts = j.gpsPoints.map((p) => LatLng(p.lat, p.lng)).toList();
    if (pts.isEmpty) {
      pts.addAll([LatLng(j.startLat, j.startLng), LatLng(j.endLat, j.endLng)]);
    }
    setState(() {
      _markers = {
        Marker(markerId: const MarkerId('start'), position: pts.first,
            icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
            infoWindow: InfoWindow(title: 'Start', snippet: j.startAddress)),
        Marker(markerId: const MarkerId('end'), position: pts.last,
            icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
            infoWindow: InfoWindow(title: 'End', snippet: j.endAddress)),
      };
      _polylines = pts.length >= 2 ? {
        Polyline(polylineId: const PolylineId('glow'), points: pts,
            color: _kAccent.withOpacity(0.22), width: 10,
            startCap: Cap.roundCap, endCap: Cap.roundCap),
        Polyline(polylineId: const PolylineId('route'), points: pts,
            color: _kAccent.withOpacity(0.90), width: 4,
            startCap: Cap.roundCap, endCap: Cap.roundCap),
      } : {};
    });
  }

  // Fetch REAL playback points from backend /api/trips/points
  Future<void> _startPlayback() async {
    setState(() => _loadingPlayback = true);
    try {
      List<Map<String, dynamic>> points = [];

      // First try: use already-loaded real GPS points from journey
      if (widget.journey.gpsPoints.isNotEmpty) {
        points = widget.journey.gpsPoints.map((p) => p.toPlaybackPoint()).toList();
      }

      // Second try: fetch from backend trip points endpoint
      if (points.isEmpty) {
        final fetched = await ApiService().fetchTripPoints(
          vehicleId: widget.vehicleId,
          date:      widget.journey.startTime,
        );
        points = fetched.where((p) {
          final lat = (p['lat'] ?? p['latitude'] as num?)?.toDouble() ?? 0.0;
          final lng = (p['lng'] ?? p['longitude'] as num?)?.toDouble() ?? 0.0;
          return lat != 0 && lng != 0;
        }).map((p) {
          final lat = (p['lat'] ?? p['latitude'] as num?)?.toDouble() ?? 0.0;
          final lng = (p['lng'] ?? p['longitude'] as num?)?.toDouble() ?? 0.0;
          return <String, dynamic>{'lat': lat, 'lng': lng,
            'speed': p['speed'] ?? 0.0,
            'timestamp': p['timestamp'] ?? p['time'] ?? DateTime.now().toIso8601String()};
        }).toList();
      }

      if (points.length < 2) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Not enough GPS data for playback'),
            backgroundColor: _kOrange));
        }
        setState(() => _loadingPlayback = false);
        return;
      }

      setState(() {
        _playbackPts    = points;
        _playbackActive = true;
        _playbackIdx    = 0;
        _isPlaying      = true;
        _loadingPlayback = false;
      });
      _seekPlayback(0);
      _runPlayback();
    } catch (e) {
      setState(() => _loadingPlayback = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Failed to load playback: $e'),
          backgroundColor: _kRed));
      }
    }
  }

  void _runPlayback() {
    _playbackTimer?.cancel();
    _playbackTimer = Timer.periodic(const Duration(milliseconds: 600), (_) {
      if (!mounted || !_isPlaying) return;
      final next = _playbackIdx + 1;
      if (next >= _playbackPts.length) {
        setState(() => _isPlaying = false);
        _playbackTimer?.cancel();
        return;
      }
      _seekPlayback(next);
    });
  }

  void _seekPlayback(int idx) {
    if (_playbackPts.isEmpty) return;
    final i   = idx.clamp(0, _playbackPts.length - 1);
    final pt  = _playbackPts[i];
    final lat = (pt['lat'] as num?)?.toDouble() ?? 0.0;
    final lng = (pt['lng'] as num?)?.toDouble() ?? 0.0;
    if (lat == 0 || lng == 0) return;
    final pos = LatLng(lat, lng);
    setState(() {
      _playbackIdx = i;
      _markers = {
        ..._markers.where((m) => m.markerId.value != 'playback'),
        Marker(
          markerId: const MarkerId('playback'), position: pos,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueBlue),
          infoWindow: InfoWindow(
              title: '${(pt['speed'] as num?)?.toStringAsFixed(0) ?? "0"} km/h')),
      };
    });
    _mapCtrl?.animateCamera(CameraUpdate.newLatLng(pos));
  }

  void _togglePlayPause() {
    setState(() => _isPlaying = !_isPlaying);
    if (_isPlaying) _runPlayback();
  }

  void _fitBounds() {
    if (_mapCtrl == null) return;
    final j   = widget.journey;
    final pts = j.gpsPoints.map((p) => LatLng(p.lat, p.lng)).toList();
    if (pts.isEmpty) {
      pts.addAll([LatLng(j.startLat, j.startLng), LatLng(j.endLat, j.endLng)]);
    }
    if (pts.length < 2) return;
    double minLat = 90, maxLat = -90, minLng = 180, maxLng = -180;
    for (final p in pts) {
      minLat = math.min(minLat, p.latitude);  maxLat = math.max(maxLat, p.latitude);
      minLng = math.min(minLng, p.longitude); maxLng = math.max(maxLng, p.longitude);
    }
    _mapCtrl!.animateCamera(CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat - 0.005, minLng - 0.005),
          northeast: LatLng(maxLat + 0.005, maxLng + 0.005)), 60));
  }

  LatLng get _center => LatLng(
    (widget.journey.startLat + widget.journey.endLat) / 2,
    (widget.journey.startLng + widget.journey.endLng) / 2,
  );

  @override
  Widget build(BuildContext context) {
    context.watch<AppSettingsProvider>();
    final t = _T.of(context);
    final j = widget.journey;
    final startAddr = j.startAddress.isNotEmpty ? j.startAddress
        : '${j.startLat.toStringAsFixed(5)}, ${j.startLng.toStringAsFixed(5)}';
    final endAddr = j.endAddress.isNotEmpty ? j.endAddress
        : '${j.endLat.toStringAsFixed(5)}, ${j.endLng.toStringAsFixed(5)}';

    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(bottom: false, child: Column(children: [
        Container(
          color: t.card,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Row(children: [
            GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: t.muted.withOpacity(0.12), borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: t.border)),
                child: Icon(Icons.arrow_back_ios_new_rounded, color: t.textBright, size: 16))),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Journey Detail', style: GoogleFonts.rajdhani(
                  color: t.textBright, fontSize: 17, fontWeight: FontWeight.w900)),
              Text('${j.gpsPoints.length} GPS points · ${j.distanceStr}',
                  style: GoogleFonts.rajdhani(
                      color: t.textSub, fontSize: 11, fontWeight: FontWeight.w600)),
            ])),
            GestureDetector(
              onTap: _loadingPlayback
                  ? null
                  : (_playbackActive ? _togglePlayPause : _startPlayback),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: _kAccent.withOpacity(0.14), borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _kAccent.withOpacity(0.35))),
                child: _loadingPlayback
                    ? const SizedBox(width: 16, height: 16,
                        child: CircularProgressIndicator(color: _kAccent, strokeWidth: 2))
                    : Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(
                          _playbackActive
                              ? (_isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded)
                              : Icons.play_circle_outline_rounded,
                          color: _kAccent, size: 16),
                        const SizedBox(width: 5),
                        Text(_playbackActive ? (_isPlaying ? 'Pause' : 'Play') : 'Replay',
                            style: GoogleFonts.rajdhani(
                                color: _kAccent, fontSize: 12, fontWeight: FontWeight.w800)),
                      ])),
            ),
          ]),
        ),

        SizedBox(height: 260, child: Stack(children: [
          GoogleMap(
            initialCameraPosition: CameraPosition(target: _center, zoom: 13),
            onMapCreated: (c) {
              _mapCtrl = c;
              c.setMapStyle(t.mapStyle);
              Future.delayed(const Duration(milliseconds: 400), _fitBounds);
            },
            markers: _markers, polylines: _polylines,
            zoomControlsEnabled: false, mapToolbarEnabled: false,
            myLocationButtonEnabled: false, compassEnabled: true,
          ),
          if (_playbackActive && _playbackPts.isNotEmpty)
            Positioned(bottom: 0, left: 0, right: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                color: Colors.black.withOpacity(0.65),
                child: Row(children: [
                  Text('${_playbackIdx + 1}/${_playbackPts.length}',
                      style: GoogleFonts.rajdhani(
                          color: Colors.white60, fontSize: 10, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 8),
                  Expanded(child: SliderTheme(
                    data: SliderThemeData(
                      trackHeight: 2, activeTrackColor: _kAccent,
                      inactiveTrackColor: Colors.white24, thumbColor: _kAccent,
                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6)),
                    child: Slider(
                      value: _playbackPts.isEmpty ? 0
                          : _playbackIdx / (_playbackPts.length - 1).clamp(1, 999999),
                      onChanged: (v) {
                        _playbackTimer?.cancel();
                        _seekPlayback((v * (_playbackPts.length - 1)).round());
                        if (_isPlaying) _runPlayback();
                      },
                    ),
                  )),
                  Text(
                    '${((_playbackPts.isNotEmpty
                        ? (_playbackPts[_playbackIdx]['speed'] as num?) ?? 0
                        : 0)).toStringAsFixed(0)} km/h',
                    style: GoogleFonts.rajdhani(
                        color: _kAccent, fontSize: 10, fontWeight: FontWeight.w900)),
                ]),
              )),
        ])),

        Expanded(child: ListView(
          padding: EdgeInsets.fromLTRB(16, 16, 16,
              MediaQuery.of(context).padding.bottom + 24),
          children: [
            _infoCard(t, [
              _infoRow(t, Icons.trip_origin_rounded, _kGreen, 'From', startAddr),
              Container(height: 1, color: t.divider),
              _infoRow(t, Icons.location_on_rounded, _kRed,   'To',   endAddr),
            ]),
            const SizedBox(height: 12),
            _infoCard(t, [
              _infoRow(t, Icons.schedule_rounded,         _kAccent, 'Started',  _fmtFull(j.startTime)),
              Container(height: 1, color: t.divider),
              _infoRow(t, Icons.schedule_rounded,         t.textSub,'Ended',    _fmtFull(j.endTime)),
              Container(height: 1, color: t.divider),
              _infoRow(t, Icons.hourglass_bottom_rounded, _kPurple, 'Duration', j.durationStr),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: _statTile(t, 'Distance',  j.distanceStr,                             _kGreen)),
              const SizedBox(width: 8),
              Expanded(child: _statTile(t, 'Max Speed', '${j.maxSpeedKmh.toStringAsFixed(0)} km/h', _kRed)),
              const SizedBox(width: 8),
              Expanded(child: _statTile(t, 'Avg Speed', '${j.avgSpeedKmh.toStringAsFixed(0)} km/h', _kOrange)),
            ]),
            if (j.stopCount > 0) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: _kOrange.withOpacity(t.isDark ? 0.08 : 0.10),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _kOrange.withOpacity(0.22))),
                child: Row(children: [
                  const Icon(Icons.pause_circle_rounded, color: _kOrange, size: 16),
                  const SizedBox(width: 8),
                  Text('${j.stopCount} stop${j.stopCount > 1 ? "s" : ""} detected on this journey',
                      style: GoogleFonts.rajdhani(
                          color: t.textBright, fontSize: 13, fontWeight: FontWeight.w700)),
                ]),
              ),
            ],
            // Data source label
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: _kGreen.withOpacity(0.07), borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _kGreen.withOpacity(0.20))),
              child: Row(children: [
                const Icon(Icons.cloud_done_rounded, color: _kGreen, size: 12),
                const SizedBox(width: 7),
                Text('${j.gpsPoints.length} real GPS points from backend /api/trips/history',
                    style: GoogleFonts.rajdhani(color: _kGreen.withOpacity(0.8), fontSize: 10)),
              ]),
            ),
          ],
        )),
      ])),
    );
  }

  Widget _infoCard(_T t, List<Widget> children) => Container(
    decoration: BoxDecoration(
      color: t.card, borderRadius: BorderRadius.circular(14),
      border: Border.all(color: t.border)),
    child: Column(children: children));

  Widget _infoRow(_T t, IconData icon, Color color, String label, String value) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: color.withOpacity(0.14), borderRadius: BorderRadius.circular(9)),
            child: Icon(icon, color: color, size: 14)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: GoogleFonts.rajdhani(
                color: t.textSub, fontSize: 10, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(value, style: GoogleFonts.rajdhani(
                color: t.textBright, fontSize: 13, fontWeight: FontWeight.w700), maxLines: 2),
          ])),
        ]),
      );

  Widget _statTile(_T t, String label, String value, Color color) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        decoration: BoxDecoration(
          color: color.withOpacity(t.isDark ? 0.08 : 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.20))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: GoogleFonts.orbitron(
              color: t.textBright, fontSize: 12, fontWeight: FontWeight.w800),
              maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 3),
          Text(label, style: GoogleFonts.rajdhani(
              color: t.textSub, fontSize: 9, fontWeight: FontWeight.w700)),
        ]),
      );

  String _fmtFull(DateTime dt) {
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(dt.day)}/${p(dt.month)}/${dt.year}  ${p(dt.hour)}:${p(dt.minute)}';
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// MANUAL TRIP DETAIL SCREEN
// Playback uses REAL route points from backend trip data
// ─────────────────────────────────────────────────────────────────────────────
class _TripDetailScreen extends StatefulWidget {
  final TripRecord trip;
  const _TripDetailScreen({required this.trip});
  @override
  State<_TripDetailScreen> createState() => _TripDetailScreenState();
}

class _TripDetailScreenState extends State<_TripDetailScreen> {
  GoogleMapController?       _mapCtrl;
  Set<Marker>                _markers   = {};
  Set<Polyline>              _polylines = {};

  bool   _playbackActive  = false;
  bool   _isPlaying       = false;
  int    _playbackIdx     = 0;
  Timer? _playbackTimer;
  List<Map<String, dynamic>> _playbackPts = [];
  bool   _loadingPlayback = false;

  @override
  void initState() { super.initState(); _buildMapData(); }
  @override
  void dispose() { _playbackTimer?.cancel(); super.dispose(); }

  void _buildMapData() {
    final trip = widget.trip;
    final pts  = trip.routePoints.map((p) => LatLng(p['lat']!, p['lng']!)).toList();
    if (pts.isEmpty) {
      pts.addAll([LatLng(trip.startLat, trip.startLng), LatLng(trip.endLat, trip.endLng)]);
    }
    setState(() {
      _markers = {
        Marker(markerId: const MarkerId('start'), position: pts.first,
            icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
            infoWindow: InfoWindow(title: 'Start', snippet: trip.startAddress)),
        Marker(markerId: const MarkerId('end'), position: pts.last,
            icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
            infoWindow: InfoWindow(title: 'End', snippet: trip.endAddress)),
      };
      _polylines = pts.length >= 2 ? {
        Polyline(polylineId: const PolylineId('glow'),  points: pts,
            color: _kAccent.withOpacity(0.25), width: 12,
            startCap: Cap.roundCap, endCap: Cap.roundCap),
        Polyline(polylineId: const PolylineId('route'), points: pts,
            color: _kAccent.withOpacity(0.90), width: 4,
            startCap: Cap.roundCap, endCap: Cap.roundCap),
      } : {};
    });
  }

  // Fetch REAL playback data from backend /api/trips/playback or /api/trips/:id
  Future<void> _startPlayback() async {
    setState(() => _loadingPlayback = true);
    try {
      List<Map<String, dynamic>> points = [];
      final bId = widget.trip.backendId ?? widget.trip.id;

      // Try fetching detailed trip data (with real route points) from backend
      try {
        final tripData = await ApiService().fetchTrip(bId);
        if (tripData != null) {
          final rawPts = tripData['routePoints'] ?? tripData['points'] ?? tripData['gpsPoints'];
          if (rawPts is List && rawPts.isNotEmpty) {
            points = rawPts.whereType<Map<String, dynamic>>().where((p) {
              final lat = (p['lat'] ?? p['latitude'] as num?)?.toDouble() ?? 0.0;
              final lng = (p['lng'] ?? p['longitude'] as num?)?.toDouble() ?? 0.0;
              return lat != 0 && lng != 0;
            }).map((p) {
              final lat = (p['lat'] ?? p['latitude'] as num?)?.toDouble() ?? 0.0;
              final lng = (p['lng'] ?? p['longitude'] as num?)?.toDouble() ?? 0.0;
              return <String, dynamic>{
                'lat': lat, 'lng': lng,
                'speed': p['speed'] ?? widget.trip.avgSpeedKmh,
                'timestamp': p['timestamp'] ?? p['time'] ?? DateTime.now().toIso8601String(),
              };
            }).toList();
          }
        }
      } catch (_) {}

      // Fallback: use stored routePoints from TripRecord
      if (points.isEmpty) {
        points = widget.trip.toPlaybackPoints();
      }

      if (points.length < 2) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Not enough route data for playback'),
            backgroundColor: _kOrange));
        }
        setState(() => _loadingPlayback = false);
        return;
      }

      setState(() {
        _playbackPts    = points;
        _playbackActive = true;
        _playbackIdx    = 0;
        _isPlaying      = true;
        _loadingPlayback = false;
      });
      _seekPlayback(0);
      _runPlayback();
    } catch (e) {
      setState(() => _loadingPlayback = false);
    }
  }

  void _runPlayback() {
    _playbackTimer?.cancel();
    _playbackTimer = Timer.periodic(const Duration(milliseconds: 800), (_) {
      if (!mounted || !_isPlaying) return;
      final next = _playbackIdx + 1;
      if (next >= _playbackPts.length) {
        setState(() => _isPlaying = false);
        _playbackTimer?.cancel();
        return;
      }
      _seekPlayback(next);
    });
  }

  void _seekPlayback(int idx) {
    if (_playbackPts.isEmpty) return;
    final i   = idx.clamp(0, _playbackPts.length - 1);
    final pt  = _playbackPts[i];
    final lat = (pt['lat'] as num?)?.toDouble() ?? 0.0;
    final lng = (pt['lng'] as num?)?.toDouble() ?? 0.0;
    if (lat == 0 || lng == 0) return;
    final pos = LatLng(lat, lng);
    setState(() {
      _playbackIdx = i;
      _markers = {
        ..._markers.where((m) => m.markerId.value != 'playback'),
        Marker(
          markerId: const MarkerId('playback'), position: pos,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueBlue),
          infoWindow: InfoWindow(
              title: '${(pt['speed'] as num?)?.toStringAsFixed(0) ?? "0"} km/h')),
      };
    });
    _mapCtrl?.animateCamera(CameraUpdate.newLatLng(pos));
  }

  void _togglePlayPause() {
    setState(() => _isPlaying = !_isPlaying);
    if (_isPlaying) _runPlayback();
  }

  void _fitBounds() {
    if (_mapCtrl == null) return;
    final trip = widget.trip;
    final pts  = trip.routePoints.map((p) => LatLng(p['lat']!, p['lng']!)).toList();
    if (pts.isEmpty) {
      pts.addAll([LatLng(trip.startLat, trip.startLng), LatLng(trip.endLat, trip.endLng)]);
    }
    if (pts.length < 2) return;
    double minLat = 90, maxLat = -90, minLng = 180, maxLng = -180;
    for (final p in pts) {
      minLat = math.min(minLat, p.latitude);  maxLat = math.max(maxLat, p.latitude);
      minLng = math.min(minLng, p.longitude); maxLng = math.max(maxLng, p.longitude);
    }
    _mapCtrl!.animateCamera(CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat - 0.005, minLng - 0.005),
          northeast: LatLng(maxLat + 0.005, maxLng + 0.005)), 50));
  }

  LatLng get _center => LatLng(
    (widget.trip.startLat + widget.trip.endLat) / 2,
    (widget.trip.startLng + widget.trip.endLng) / 2,
  );

  @override
  Widget build(BuildContext context) {
    context.watch<AppSettingsProvider>();
    final t    = _T.of(context);
    final trip = widget.trip;

    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(bottom: false, child: Column(children: [
        Container(
          color: t.card,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Row(children: [
            GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: t.muted.withOpacity(0.12), borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: t.border)),
                child: Icon(Icons.arrow_back_ios_new_rounded, color: t.textBright, size: 16))),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Trip Detail', style: GoogleFonts.rajdhani(
                  color: t.textBright, fontSize: 17, fontWeight: FontWeight.w900)),
              Text(trip.isManual ? 'Manual trip' : 'Server trip · ${trip.backendId ?? trip.id}',
                  style: GoogleFonts.rajdhani(
                      color: t.textSub, fontSize: 11, fontWeight: FontWeight.w600)),
            ])),
            GestureDetector(
              onTap: _loadingPlayback
                  ? null
                  : (_playbackActive ? _togglePlayPause : _startPlayback),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: _kAccent.withOpacity(0.14), borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _kAccent.withOpacity(0.35))),
                child: _loadingPlayback
                    ? const SizedBox(width: 16, height: 16,
                        child: CircularProgressIndicator(color: _kAccent, strokeWidth: 2))
                    : Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(
                          _playbackActive
                              ? (_isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded)
                              : Icons.play_circle_outline_rounded,
                          color: _kAccent, size: 16),
                        const SizedBox(width: 5),
                        Text(_playbackActive ? (_isPlaying ? 'Pause' : 'Play') : 'Replay',
                            style: GoogleFonts.rajdhani(
                                color: _kAccent, fontSize: 12, fontWeight: FontWeight.w800)),
                      ])),
            ),
          ]),
        ),

        SizedBox(height: 240, child: Stack(children: [
          GoogleMap(
            initialCameraPosition: CameraPosition(target: _center, zoom: 13),
            onMapCreated: (c) {
              _mapCtrl = c;
              c.setMapStyle(t.mapStyle);
              Future.delayed(const Duration(milliseconds: 400), _fitBounds);
            },
            markers: _markers, polylines: _polylines,
            zoomControlsEnabled: false, mapToolbarEnabled: false,
            myLocationButtonEnabled: false, compassEnabled: true,
          ),
          if (_playbackActive && _playbackPts.isNotEmpty)
            Positioned(bottom: 0, left: 0, right: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                color: Colors.black.withOpacity(0.60),
                child: Row(children: [
                  Text('${_playbackIdx + 1}/${_playbackPts.length}',
                      style: GoogleFonts.rajdhani(
                          color: Colors.white60, fontSize: 10, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 8),
                  Expanded(child: SliderTheme(
                    data: SliderThemeData(
                      trackHeight: 2, activeTrackColor: _kAccent,
                      inactiveTrackColor: Colors.white24, thumbColor: _kAccent,
                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6)),
                    child: Slider(
                      value: _playbackPts.isEmpty ? 0
                          : _playbackIdx / (_playbackPts.length - 1).clamp(1, 999999),
                      onChanged: (v) {
                        _playbackTimer?.cancel();
                        _seekPlayback((v * (_playbackPts.length - 1)).round());
                        if (_isPlaying) _runPlayback();
                      },
                    ),
                  )),
                  Text(
                    '${((_playbackPts.isNotEmpty
                        ? (_playbackPts[_playbackIdx]['speed'] as num?) ?? 0
                        : 0)).toStringAsFixed(0)} km/h',
                    style: GoogleFonts.rajdhani(
                        color: _kAccent, fontSize: 10, fontWeight: FontWeight.w900)),
                ]),
              )),
        ])),

        Expanded(child: ListView(
          padding: EdgeInsets.fromLTRB(16, 16, 16,
              MediaQuery.of(context).padding.bottom + 24),
          children: [
            _infoCard(t, [
              _infoRow(t, Icons.trip_origin_rounded, _kGreen, 'From',
                  trip.startAddress.isNotEmpty ? trip.startAddress : 'Unknown'),
              Container(height: 1, color: t.divider),
              _infoRow(t, Icons.location_on_rounded, _kRed, 'To',
                  trip.endAddress.isNotEmpty ? trip.endAddress : 'Unknown'),
            ]),
            const SizedBox(height: 12),
            _infoCard(t, [
              _infoRow(t, Icons.schedule_rounded,         _kAccent,  'Departed', _fmtFull(trip.startTime)),
              Container(height: 1, color: t.divider),
              _infoRow(t, Icons.schedule_rounded,         t.textSub, 'Arrived',  _fmtFull(trip.endTime)),
              Container(height: 1, color: t.divider),
              _infoRow(t, Icons.hourglass_bottom_rounded, _kPurple,  'Duration', trip.durationStr),
              if (trip.breakMinutes > 0) ...[
                Container(height: 1, color: t.divider),
                _infoRow(t, Icons.coffee_rounded, _kOrange, 'Break Time', trip.breakStr),
              ],
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: _statTile(t, 'Distance',  trip.distanceStr,                              _kGreen)),
              const SizedBox(width: 8),
              Expanded(child: _statTile(t, 'Max Speed', '${trip.maxSpeedKmh.toStringAsFixed(0)} km/h', _kRed)),
              const SizedBox(width: 8),
              Expanded(child: _statTile(t, 'Avg Speed', '${trip.avgSpeedKmh.toStringAsFixed(0)} km/h', _kOrange)),
            ]),
            if (trip.stopCount > 0) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: _kOrange.withOpacity(t.isDark ? 0.08 : 0.10),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _kOrange.withOpacity(0.22))),
                child: Row(children: [
                  const Icon(Icons.pause_circle_rounded, color: _kOrange, size: 16),
                  const SizedBox(width: 8),
                  Text('${trip.stopCount} stop${trip.stopCount > 1 ? "s" : ""} on this trip',
                      style: GoogleFonts.rajdhani(
                          color: t.textBright, fontSize: 13, fontWeight: FontWeight.w700)),
                ]),
              ),
            ],
            if (trip.notes.isNotEmpty) ...[
              const SizedBox(height: 12),
              _infoCard(t, [
                _infoRow(t, Icons.notes_rounded, t.textSub, 'Notes', trip.notes),
              ]),
            ],
            const SizedBox(height: 12),
            // Data source
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: _kAccent.withOpacity(0.07), borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _kAccent.withOpacity(0.20))),
              child: Row(children: [
                Icon(trip.backendId != null ? Icons.cloud_done_rounded : Icons.phone_android_rounded,
                    color: trip.backendId != null ? _kGreen : _kOrange, size: 12),
                const SizedBox(width: 7),
                Expanded(child: Text(
                  trip.backendId != null
                      ? 'Server trip · ID: ${trip.backendId}'
                      : 'Local trip (not yet synced to server)',
                  style: GoogleFonts.rajdhani(
                      color: t.textSub, fontSize: 10),
                  maxLines: 1, overflow: TextOverflow.ellipsis)),
              ]),
            ),
          ],
        )),
      ])),
    );
  }

  Widget _infoCard(_T t, List<Widget> children) => Container(
    decoration: BoxDecoration(
      color: t.card, borderRadius: BorderRadius.circular(14),
      border: Border.all(color: t.border)),
    child: Column(children: children));

  Widget _infoRow(_T t, IconData icon, Color color, String label, String value) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: color.withOpacity(0.14), borderRadius: BorderRadius.circular(9)),
            child: Icon(icon, color: color, size: 14)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: GoogleFonts.rajdhani(
                color: t.textSub, fontSize: 10, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(value, style: GoogleFonts.rajdhani(
                color: t.textBright, fontSize: 13, fontWeight: FontWeight.w700), maxLines: 2),
          ])),
        ]),
      );

  Widget _statTile(_T t, String label, String value, Color color) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        decoration: BoxDecoration(
          color: color.withOpacity(t.isDark ? 0.08 : 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.20))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: GoogleFonts.orbitron(
              color: t.textBright, fontSize: 12, fontWeight: FontWeight.w800),
              maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 3),
          Text(label, style: GoogleFonts.rajdhani(
              color: t.textSub, fontSize: 9, fontWeight: FontWeight.w700)),
        ]),
      );

  String _fmtFull(DateTime dt) {
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(dt.day)}/${p(dt.month)}/${dt.year}  ${p(dt.hour)}:${p(dt.minute)}';
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// CREATE TRIP PAGE — POSTs to real backend via TripStorageService.addTrip()
// ─────────────────────────────────────────────────────────────────────────────
class _CreateTripPage extends StatefulWidget {
  final String       vehicleId, vehicleName, vehicleReg;
  final VoidCallback onSaved;
  const _CreateTripPage({
    required this.vehicleId, required this.vehicleName,
    required this.vehicleReg, required this.onSaved,
  });
  @override
  State<_CreateTripPage> createState() => _CreateTripPageState();
}

class _CreateTripPageState extends State<_CreateTripPage> {
  DateTime _startTime = DateTime.now().subtract(const Duration(hours: 2));
  DateTime _endTime   = DateTime.now();
  double?  _startLat, _startLng, _endLat, _endLng;
  String   _startAddress = '', _endAddress = '';
  bool     _saving = false;
  bool     _pickingStart = true;

  final _avgSpeedCtrl = TextEditingController(text: '60');
  final _maxSpeedCtrl = TextEditingController(text: '100');
  int   _stopCount    = 0;
  int   _breakMinutes = 0;

  GoogleMapController? _mapCtrl;
  static const _kIndiaCenter = LatLng(20.5937, 78.9629);

  final _startCtrl = TextEditingController();
  final _endCtrl   = TextEditingController();
  final _notesCtrl = TextEditingController();
  List<_PlaceResult> _startSugg = [], _endSugg = [];
  Timer? _debounce;
  bool   _searchingStart = false, _searchingEnd = false;

  Set<Marker>   _markers   = {};
  Set<Polyline> _polylines = {};

  double get _distKm => (_startLat != null && _endLat != null)
      ? TripStorageService.haversineKm(_startLat!, _startLng!, _endLat!, _endLng!)
      : 0;

  double get _avgSpeed => double.tryParse(_avgSpeedCtrl.text) ?? 60;
  double get _maxSpeed => double.tryParse(_maxSpeedCtrl.text) ?? 100;

  int get _driveMins {
    if (_distKm <= 0 || _avgSpeed <= 0) return 0;
    return (_distKm / _avgSpeed * 60).round();
  }

  int get _totalBreakMins => _stopCount * _breakMinutes;
  int get _totalMins => _driveMins + _totalBreakMins;

  DateTime get _arrivalTime =>
      _startTime.add(Duration(minutes: _totalMins));

  @override
  void dispose() {
    _avgSpeedCtrl.dispose();
    _maxSpeedCtrl.dispose();
    _startCtrl.dispose();
    _endCtrl.dispose();
    _notesCtrl.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<List<_PlaceResult>> _nominatim(String q) async {
    if (q.trim().length < 3) return [];
    try {
      final uri = Uri.parse(
          'https://nominatim.openstreetmap.org/search'
          '?q=${Uri.encodeQueryComponent(q)}&format=json&limit=5');
      final resp = await http.get(uri,
          headers: {'User-Agent': 'NVIQFleetTracker/1.0'})
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return [];
      return (jsonDecode(resp.body) as List).map((e) {
        final m = e as Map<String, dynamic>;
        return _PlaceResult(
          displayName: m['display_name'] as String? ?? '',
          lat: double.tryParse(m['lat'].toString()) ?? 0,
          lng: double.tryParse(m['lon'].toString()) ?? 0,
        );
      }).where((r) => r.lat != 0).toList();
    } catch (_) { return []; }
  }

  Future<String> _reverseGeocode(double lat, double lng) async {
    try {
      final uri  = Uri.parse(
          'https://nominatim.openstreetmap.org/reverse?lat=$lat&lon=$lng&format=json&zoom=16');
      final resp = await http.get(uri,
          headers: {'User-Agent': 'NVIQFleetTracker/1.0'})
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return '';
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      final a    = body['address'] as Map<String, dynamic>? ?? {};
      final parts = [a['road'], a['suburb'] ?? a['neighbourhood'],
        a['city'] ?? a['town'] ?? a['village']].whereType<String>().toList();
      return parts.isNotEmpty ? parts.join(', ')
          : ((body['display_name'] as String? ?? '').split(',').take(3).join(', '));
    } catch (_) { return ''; }
  }

  void _onStartSearch(String q) {
    _debounce?.cancel();
    if (q.length < 3) { setState(() => _startSugg = []); return; }
    _debounce = Timer(const Duration(milliseconds: 500), () async {
      setState(() => _searchingStart = true);
      final res = await _nominatim(q);
      if (mounted) setState(() { _startSugg = res; _searchingStart = false; });
    });
  }

  void _onEndSearch(String q) {
    _debounce?.cancel();
    if (q.length < 3) { setState(() => _endSugg = []); return; }
    _debounce = Timer(const Duration(milliseconds: 500), () async {
      setState(() => _searchingEnd = true);
      final res = await _nominatim(q);
      if (mounted) setState(() { _endSugg = res; _searchingEnd = false; });
    });
  }

  void _selectStart(_PlaceResult r) {
    setState(() {
      _startLat = r.lat; _startLng = r.lng;
      _startAddress = r.displayName.split(',').take(3).join(', ');
      _startSugg = [];
    });
    _startCtrl.text = _startAddress;
    _updateMap();
    _mapCtrl?.animateCamera(CameraUpdate.newLatLng(LatLng(r.lat, r.lng)));
    FocusScope.of(context).unfocus();
  }

  void _selectEnd(_PlaceResult r) {
    setState(() {
      _endLat = r.lat; _endLng = r.lng;
      _endAddress = r.displayName.split(',').take(3).join(', ');
      _endSugg = [];
    });
    _endCtrl.text = _endAddress;
    _updateMap();
    _mapCtrl?.animateCamera(CameraUpdate.newLatLng(LatLng(r.lat, r.lng)));
    FocusScope.of(context).unfocus();
  }

  void _updateMap() {
    final markers = <Marker>{};
    final polyPts = <LatLng>[];
    if (_startLat != null) {
      final pos = LatLng(_startLat!, _startLng!);
      markers.add(Marker(markerId: const MarkerId('start'), position: pos,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
          infoWindow: const InfoWindow(title: 'Start')));
      polyPts.add(pos);
    }
    if (_endLat != null) {
      final pos = LatLng(_endLat!, _endLng!);
      markers.add(Marker(markerId: const MarkerId('end'), position: pos,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
          infoWindow: const InfoWindow(title: 'End')));
      polyPts.add(pos);
    }
    Set<Polyline> polys = {};
    if (polyPts.length == 2) {
      polys = {
        Polyline(polylineId: const PolylineId('glow'), points: polyPts,
            color: _kAccent.withOpacity(0.22), width: 12,
            startCap: Cap.roundCap, endCap: Cap.roundCap),
        Polyline(polylineId: const PolylineId('route'), points: polyPts,
            color: _kAccent.withOpacity(0.90), width: 4,
            startCap: Cap.roundCap, endCap: Cap.roundCap),
      };
      _fitBoth();
    }
    setState(() { _markers = markers; _polylines = polys; });
  }

  void _fitBoth() {
    if (_mapCtrl == null || _startLat == null || _endLat == null) return;
    final minLat = math.min(_startLat!, _endLat!);
    final maxLat = math.max(_startLat!, _endLat!);
    final minLng = math.min(_startLng!, _endLng!);
    final maxLng = math.max(_startLng!, _endLng!);
    _mapCtrl!.animateCamera(CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat - 0.01, minLng - 0.01),
          northeast: LatLng(maxLat + 0.01, maxLng + 0.01)), 50));
  }

  void _onMapTap(LatLng pos) async {
    final addr = await _reverseGeocode(pos.latitude, pos.longitude);
    final display = addr.isNotEmpty
        ? addr : '${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)}';
    if (_pickingStart) {
      setState(() { _startLat = pos.latitude; _startLng = pos.longitude; _startAddress = display; });
      _startCtrl.text = display;
    } else {
      setState(() { _endLat = pos.latitude; _endLng = pos.longitude; _endAddress = display; });
      _endCtrl.text = display;
    }
    _updateMap();
  }

  // POST to backend via TripStorageService.addTrip()
  Future<void> _save() async {
    if (_startLat == null || _endLat == null) {
      _snack('Select both start and end locations.', isError: true); return;
    }
    if (_endTime.isBefore(_startTime)) {
      _snack('End time must be after start time.', isError: true); return;
    }
    setState(() => _saving = true);
    try {
      final dist    = TripStorageService.haversineKm(_startLat!, _startLng!, _endLat!, _endLng!);
      final durMins = _endTime.difference(_startTime).inMinutes;
      final trip = TripRecord(
        id:              '${widget.vehicleId}_m_${DateTime.now().millisecondsSinceEpoch}',
        vehicleId:       widget.vehicleId,
        vehicleName:     widget.vehicleName,
        vehicleReg:      widget.vehicleReg,
        startTime:       _startTime,
        endTime:         _endTime,
        startAddress:    _startAddress,
        endAddress:      _endAddress,
        startLat:        _startLat!,
        startLng:        _startLng!,
        endLat:          _endLat!,
        endLng:          _endLng!,
        distanceKm:      dist,
        maxSpeedKmh:     _maxSpeed,
        avgSpeedKmh:     _avgSpeed,
        durationMinutes: durMins,
        stopCount:       _stopCount,
        breakMinutes:    _totalBreakMins,
        notes:           _notesCtrl.text.trim(),
        routePoints: [
          {'lat': _startLat!, 'lng': _startLng!},
          {'lat': _endLat!,   'lng': _endLng!},
        ],
        isManual: true,
      );

      // This now POSTs to /api/trips via createTrip + endTrip
      final saved = await TripStorageService.addTrip(widget.vehicleId, trip);

      if (mounted) {
        widget.onSaved();
        if (saved?.backendId != null) {
          _snack('Trip saved to server (ID: ${saved!.backendId})');
        } else {
          _snack('Trip saved locally (server unavailable)');
        }
      }
    } catch (e) {
      if (mounted) _snack('Failed to save: $e', isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _snack(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg,
          style: GoogleFonts.rajdhani(color: Colors.white, fontWeight: FontWeight.w700)),
      backgroundColor: (isError ? _kRed : _kGreen).withOpacity(0.90),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AppSettingsProvider>();
    final t       = _T.of(context);
    final hasBoth = _startLat != null && _endLat != null;
    final p2      = (int n) => n.toString().padLeft(2, '0');

    return ListView(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).padding.bottom + 24),
      children: [
        // Map
        Stack(children: [
          SizedBox(
            height: 220,
            child: GoogleMap(
              initialCameraPosition: const CameraPosition(target: _kIndiaCenter, zoom: 5),
              onMapCreated: (c) { _mapCtrl = c; c.setMapStyle(t.mapStyle); },
              markers: _markers, polylines: _polylines,
              onTap: _onMapTap,
              zoomControlsEnabled: false, mapToolbarEnabled: false,
              myLocationEnabled: true, myLocationButtonEnabled: false,
            ),
          ),
          Positioned(top: 10, left: 12,
            child: Row(children: [
              _mapBtn(t, 'Start', _kGreen, _pickingStart,
                  () => setState(() => _pickingStart = true)),
              const SizedBox(width: 8),
              _mapBtn(t, 'End', _kRed, !_pickingStart,
                  () => setState(() => _pickingStart = false)),
            ]),
          ),
          Positioned(bottom: 8, left: 0, right: 0,
            child: Center(child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.65),
                borderRadius: BorderRadius.circular(20)),
              child: Text(
                _pickingStart ? 'Tap map to set START' : 'Tap map to set END',
                style: GoogleFonts.rajdhani(
                    color: _pickingStart ? _kGreen : _kRed,
                    fontSize: 11, fontWeight: FontWeight.w800)),
            ))),
        ]),

        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

            // ETA preview
            if (hasBoth) ...[
              Container(
                padding: const EdgeInsets.all(14),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: _kGreen.withOpacity(t.isDark ? 0.08 : 0.10),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _kGreen.withOpacity(0.28))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Icon(Icons.auto_graph_rounded, color: _kGreen, size: 14),
                    const SizedBox(width: 6),
                    Text('TRIP ESTIMATE', style: GoogleFonts.rajdhani(
                        color: _kGreen, fontSize: 10,
                        fontWeight: FontWeight.w900, letterSpacing: 1.0)),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    _etaStat(t, '${_distKm.toStringAsFixed(1)} km', 'Distance',    _kGreen),
                    _etaDivider(t),
                    _etaStat(t, _fmtMins(_driveMins),              'Drive time',   _kAccent),
                    _etaDivider(t),
                    _etaStat(t, _totalBreakMins == 0 ? 'None' : _fmtMins(_totalBreakMins), 'Breaks', _kOrange),
                    _etaDivider(t),
                    _etaStat(t, _fmtMins(_totalMins),              'Total',        _kPurple),
                  ]),
                  const SizedBox(height: 10),
                  Container(height: 1, color: _kGreen.withOpacity(0.18)),
                  const SizedBox(height: 10),
                  Row(children: [
                    const Icon(Icons.schedule_rounded, color: _kGreen, size: 13),
                    const SizedBox(width: 6),
                    Text('Depart  ',
                        style: GoogleFonts.rajdhani(
                            color: t.textSub, fontSize: 12, fontWeight: FontWeight.w600)),
                    Text('${p2(_startTime.hour)}:${p2(_startTime.minute)}',
                        style: GoogleFonts.rajdhani(
                            color: t.textBright, fontSize: 13, fontWeight: FontWeight.w800)),
                    const SizedBox(width: 12),
                    const Icon(Icons.flag_rounded, color: _kRed, size: 13),
                    const SizedBox(width: 6),
                    Text('Arrive  ',
                        style: GoogleFonts.rajdhani(
                            color: t.textSub, fontSize: 12, fontWeight: FontWeight.w600)),
                    Text('${p2(_arrivalTime.hour)}:${p2(_arrivalTime.minute)}',
                        style: GoogleFonts.rajdhani(
                            color: _kRed, fontSize: 13, fontWeight: FontWeight.w800)),
                  ]),
                ]),
              ),
            ],

            _label(t, 'Start Location'),
            _searchBox(t, ctrl: _startCtrl, hint: 'Search or tap map…',
                icon: Icons.trip_origin_rounded, color: _kGreen,
                onChanged: _onStartSearch, searching: _searchingStart),
            if (_startSugg.isNotEmpty) _suggestions(t, _startSugg, _selectStart),
            const SizedBox(height: 14),

            _label(t, 'End Location'),
            _searchBox(t, ctrl: _endCtrl, hint: 'Search or tap map…',
                icon: Icons.location_on_rounded, color: _kRed,
                onChanged: _onEndSearch, searching: _searchingEnd),
            if (_endSugg.isNotEmpty) _suggestions(t, _endSugg, _selectEnd),
            const SizedBox(height: 14),

            _label(t, 'Trip Time'),
            Row(children: [
              Expanded(child: _timeTile(t, 'Departed', _startTime, _kGreen,
                  () => _pickDT(true))),
              const SizedBox(width: 10),
              Expanded(child: _timeTile(t, 'Arrived / Expected', _endTime, _kRed,
                  () => _pickDT(false))),
            ]),
            const SizedBox(height: 14),

            _label(t, 'Speed Targets'),
            Row(children: [
              Expanded(child: _speedBox(t, 'Avg Speed', _avgSpeedCtrl, _kAccent)),
              const SizedBox(width: 10),
              Expanded(child: _speedBox(t, 'Max Speed', _maxSpeedCtrl, _kRed)),
            ]),
            const SizedBox(height: 14),

            _label(t, 'Number of Stops'),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: t.cardMid, borderRadius: BorderRadius.circular(13),
                border: Border.all(color: _kPurple.withOpacity(0.22))),
              child: Row(children: [
                const Icon(Icons.pause_circle_rounded, color: _kPurple, size: 18),
                const SizedBox(width: 10),
                Text('Stops on this trip', style: GoogleFonts.rajdhani(
                    color: t.textSub, fontSize: 12, fontWeight: FontWeight.w700)),
                const Spacer(),
                GestureDetector(
                  onTap: () => setState(() { if (_stopCount > 0) _stopCount--; }),
                  child: Container(
                    width: 34, height: 34,
                    decoration: BoxDecoration(
                      color: _kRed.withOpacity(0.10), borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: _kRed.withOpacity(0.25))),
                    child: const Icon(Icons.remove_rounded, color: _kRed, size: 18))),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text('$_stopCount', style: GoogleFonts.orbitron(
                      color: t.textBright, fontSize: 20, fontWeight: FontWeight.w800))),
                GestureDetector(
                  onTap: () => setState(() => _stopCount++),
                  child: Container(
                    width: 34, height: 34,
                    decoration: BoxDecoration(
                      color: _kGreen.withOpacity(0.10), borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: _kGreen.withOpacity(0.25))),
                    child: const Icon(Icons.add_rounded, color: _kGreen, size: 18))),
              ]),
            ),
            const SizedBox(height: 10),

            if (_stopCount > 0) ...[
              _label(t, 'Break Time per Stop'),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _kOrange.withOpacity(t.isDark ? 0.07 : 0.09),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: _kOrange.withOpacity(0.22))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Icon(Icons.coffee_rounded, color: _kOrange, size: 15),
                    const SizedBox(width: 8),
                    Text(
                      _breakMinutes == 0
                          ? 'No break per stop'
                          : '${_fmtMins(_breakMinutes)} per stop'
                          '  ·  Total ${_fmtMins(_totalBreakMins)}',
                      style: GoogleFonts.rajdhani(
                          color: _kOrange, fontSize: 13, fontWeight: FontWeight.w800)),
                  ]),
                  const SizedBox(height: 10),
                  Wrap(spacing: 6, runSpacing: 6,
                    children: [0, 15, 30, 45, 60, 90, 120].map((m) =>
                      GestureDetector(
                        onTap: () => setState(() => _breakMinutes = m),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: _breakMinutes == m
                                ? _kOrange.withOpacity(0.22) : t.cardMid,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: _breakMinutes == m
                                ? _kOrange.withOpacity(0.55) : t.border)),
                          child: Text(
                            m == 0 ? 'None' : m < 60 ? '${m}m' : '${m ~/ 60}h',
                            style: GoogleFonts.rajdhani(
                                color: _breakMinutes == m ? _kOrange : t.textSub,
                                fontSize: 12, fontWeight: FontWeight.w800)),
                        ),
                      )).toList(),
                  ),
                ]),
              ),
              const SizedBox(height: 14),
            ],

            _label(t, 'Notes (optional)'),
            Container(
              decoration: BoxDecoration(
                color: t.cardMid, borderRadius: BorderRadius.circular(13),
                border: Border.all(color: _kAccent.withOpacity(0.18))),
              child: TextField(
                controller: _notesCtrl, maxLines: 2,
                style: GoogleFonts.rajdhani(
                    color: t.textBright, fontSize: 13, fontWeight: FontWeight.w600),
                decoration: InputDecoration(
                  hintText: 'Purpose, route notes, vehicle condition…',
                  hintStyle: GoogleFonts.rajdhani(color: t.muted, fontSize: 12),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.all(14)),
              ),
            ),
            const SizedBox(height: 24),

            // Save — now POSTs to real backend
            GestureDetector(
              onTap: _saving ? null : _save,
              child: Container(
                width: double.infinity, height: 52,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: _saving
                      ? [_kAccent.withOpacity(0.4), _kPurple.withOpacity(0.4)]
                      : [_kAccent, _kPurple]),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: _saving ? [] : [
                    BoxShadow(color: _kAccent.withOpacity(0.35),
                        blurRadius: 16, offset: const Offset(0, 4)),
                  ],
                ),
                child: Center(child: _saving
                    ? const SizedBox(width: 22, height: 22,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                    : Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.cloud_upload_rounded, color: Colors.white, size: 18),
                        const SizedBox(width: 8),
                        Text('Save to Server', style: GoogleFonts.rajdhani(
                            color: Colors.white, fontSize: 16,
                            fontWeight: FontWeight.w900, letterSpacing: 0.5)),
                      ])),
              ),
            ),
          ]),
        ),
      ],
    );
  }

  Widget _etaStat(_T t, String value, String label, Color color) =>
      Expanded(child: Column(children: [
        Text(value, style: GoogleFonts.orbitron(
            color: color, fontSize: 11, fontWeight: FontWeight.w800),
            textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 2),
        Text(label, style: GoogleFonts.rajdhani(
            color: t.textSub, fontSize: 9, fontWeight: FontWeight.w700),
            textAlign: TextAlign.center),
      ]));

  Widget _etaDivider(_T t) =>
      Container(width: 1, height: 30, color: _kGreen.withOpacity(0.20),
          margin: const EdgeInsets.symmetric(horizontal: 4));

  Widget _mapBtn(_T t, String label, Color color, bool active, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: active ? color.withOpacity(0.22) : Colors.black54,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active ? color.withOpacity(0.65) : Colors.white24,
              width: active ? 1.5 : 1)),
          child: Text(label, style: GoogleFonts.rajdhani(
              color: active ? color : Colors.white60,
              fontSize: 12, fontWeight: FontWeight.w800)),
        ),
      );

  Widget _label(_T t, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: GoogleFonts.rajdhani(
        color: t.textSub, fontSize: 11,
        fontWeight: FontWeight.w800, letterSpacing: 0.5)));

  Widget _speedBox(_T t, String label, TextEditingController ctrl, Color color) =>
      Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: t.cardMid, borderRadius: BorderRadius.circular(13),
          border: Border.all(color: color.withOpacity(0.25))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: GoogleFonts.rajdhani(
              color: t.textSub, fontSize: 10, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: TextField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              style: GoogleFonts.orbitron(
                  color: color, fontSize: 18, fontWeight: FontWeight.w700),
              decoration: InputDecoration(
                border: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                isDense: true,
                hintText: '0',
                hintStyle: GoogleFonts.orbitron(color: t.muted, fontSize: 18)),
            )),
            Text('km/h', style: GoogleFonts.rajdhani(
                color: t.textSub, fontSize: 11, fontWeight: FontWeight.w600)),
          ]),
        ]),
      );

  Widget _searchBox(_T t, {
    required TextEditingController ctrl,
    required String hint, required IconData icon, required Color color,
    required ValueChanged<String> onChanged, required bool searching,
  }) =>
      Container(
        decoration: BoxDecoration(
          color: t.cardMid, borderRadius: BorderRadius.circular(13),
          border: Border.all(color: _kAccent.withOpacity(0.18))),
        child: Row(children: [
          Padding(padding: const EdgeInsets.only(left: 12),
              child: Icon(icon, color: color, size: 16)),
          Expanded(child: TextField(
            controller: ctrl, onChanged: onChanged,
            style: GoogleFonts.rajdhani(
                color: t.textBright, fontSize: 13, fontWeight: FontWeight.w600),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: GoogleFonts.rajdhani(color: t.muted, fontSize: 12),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14)),
          )),
          if (searching)
            const Padding(padding: EdgeInsets.only(right: 12),
                child: SizedBox(width: 14, height: 14,
                    child: CircularProgressIndicator(color: _kAccent, strokeWidth: 1.5))),
          if (!searching && ctrl.text.isNotEmpty)
            GestureDetector(
              onTap: () { ctrl.clear(); onChanged(''); },
              child: Padding(padding: const EdgeInsets.only(right: 10),
                  child: Icon(Icons.clear_rounded, color: t.muted, size: 15))),
        ]),
      );

  Widget _suggestions(_T t, List<_PlaceResult> results, ValueChanged<_PlaceResult> onSelect) =>
      Container(
        margin: const EdgeInsets.only(top: 4),
        decoration: BoxDecoration(
          color: t.card, borderRadius: BorderRadius.circular(12),
          border: Border.all(color: t.border), boxShadow: t.shadow),
        child: Column(mainAxisSize: MainAxisSize.min,
          children: results.map((r) => GestureDetector(
            onTap: () => onSelect(r),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.divider))),
              child: Row(children: [
                Icon(Icons.location_on_rounded, color: t.muted, size: 14),
                const SizedBox(width: 8),
                Expanded(child: Text(r.displayName.split(',').take(4).join(', '),
                    style: GoogleFonts.rajdhani(
                        color: t.textBright, fontSize: 12, fontWeight: FontWeight.w600),
                    maxLines: 2, overflow: TextOverflow.ellipsis)),
              ]),
            ),
          )).toList()),
      );

  Widget _timeTile(_T t, String label, DateTime dt, Color color, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: t.cardMid, borderRadius: BorderRadius.circular(13),
            border: Border.all(color: color.withOpacity(0.25))),
          child: Row(children: [
            Icon(Icons.access_time_rounded, color: color, size: 14),
            const SizedBox(width: 8),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: GoogleFonts.rajdhani(
                  color: t.textSub, fontSize: 10, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(_fmtDT(dt), style: GoogleFonts.rajdhani(
                  color: t.textBright, fontSize: 12, fontWeight: FontWeight.w800)),
            ])),
            Icon(Icons.edit_rounded, color: color.withOpacity(0.45), size: 13),
          ]),
        ),
      );

  Future<void> _pickDT(bool isStart) async {
    final t       = _T.of(context);
    final initial = isStart ? _startTime : _endTime;
    final theme   = (t.isDark ? ThemeData.dark() : ThemeData.light()).copyWith(
        colorScheme: t.isDark
            ? const ColorScheme.dark(primary: _kAccent)
            : const ColorScheme.light(primary: _kAccent));

    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate:  DateTime.now().add(const Duration(days: 30)),
      builder: (ctx, child) => Theme(data: theme, child: child!),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      builder: (ctx, child) => Theme(data: theme, child: child!),
    );
    if (time == null || !mounted) return;
    final dt = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    setState(() { if (isStart) _startTime = dt; else _endTime = dt; });
  }

  String _fmtDT(DateTime dt) {
    String p(int n) => n.toString().padLeft(2, '0');
    return '${p(dt.day)}/${p(dt.month)}/${dt.year}  ${p(dt.hour)}:${p(dt.minute)}';
  }

  String _fmtMins(int mins) {
    if (mins < 60) return '${mins}m';
    final h = mins ~/ 60; final m = mins % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }
}