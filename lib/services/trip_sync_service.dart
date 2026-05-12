// lib/services/trip_sync_service.dart
//
// ✨ NVIQ Trip Sync Service — Unified Data Source
//
// PURPOSE:
//   Single source of truth for all trip data (GPS journeys + manual trips)
//   Merges data from multiple sources with conflict resolution
//
// DATA HIERARCHY:
//   1. Backend analytics API (most authoritative)
//   2. Real backend trips from /api/trips
//   3. GPS journeys (auto-detected from device data)
//   4. Manual trips (user-created)

import 'dart:math';

import 'package:flutter/foundation.dart';

class TripSyncService {
  final dynamic fleet;  // FleetProvider
  final dynamic persistentSync;  // PersistentSyncService

  TripSyncService({
    required this.fleet,
    required this.persistentSync,
  });

  /// Single entry point: fetch all trips with conflict resolution
  Future<List<MergedTripData>> getAllTrips(
    String vehicleId,
    DateRange dateRange, {
    bool includeAnalytics = false,
  }) async {
    debugPrint('🔄 TripSyncService.getAllTrips() starting...');

    try {
      // Parallel fetch from all sources
      final futures = await Future.wait([
        _fetchBackendTrips(vehicleId, dateRange),
        _fetchGPSJourneys(vehicleId, dateRange),
        _fetchManualTrips(vehicleId, dateRange),
        if (includeAnalytics)
          _fetchAnalyticsSummary(vehicleId, dateRange)
        else
          Future.value({}),
      ], eagerError: true);

      final backendTrips = futures[0] as List<Map<String, dynamic>>;
      final gpsJourneys = futures[1] as List<Map<String, dynamic>>;
      final manualTrips = futures[2] as List<Map<String, dynamic>>;
      final analyticsSummary = futures[3] as Map<String, dynamic>;

      debugPrint('✅ Fetched: ${backendTrips.length} backend, '
          '${gpsJourneys.length} GPS, ${manualTrips.length} manual');

      // Merge with intelligent conflict resolution
      final merged = _mergeAllTrips(
        backendTrips: backendTrips,
        gpsJourneys: gpsJourneys,
        manualTrips: manualTrips,
        analyticsSummary: analyticsSummary,
      );

      debugPrint('📊 Merged into ${merged.length} unique trips');
      return merged;
    } catch (e) {
      debugPrint('❌ TripSyncService error: $e');
      rethrow;
    }
  }

  /// Fetch trips from backend API
  Future<List<Map<String, dynamic>>> _fetchBackendTrips(
    String vehicleId,
    DateRange dateRange,
  ) async {
    try {
      final result = await (fleet as dynamic).fetchTrips(
        vehicleId: vehicleId,
        fromDate: dateRange.from,
        toDate: dateRange.to,
      );

      if (result == null) return [];

      final trips = result['trips'] as List<dynamic>? ?? [];
      return trips
          .whereType<Map<String, dynamic>>()
          .toList();
    } catch (e) {
      debugPrint('⚠️ Backend trips fetch failed: $e');
      return [];
    }
  }

  /// Fetch GPS journeys from local persistent sync
  Future<List<Map<String, dynamic>>> _fetchGPSJourneys(
    String vehicleId,
    DateRange dateRange,
  ) async {
    try {
      final raw = await (fleet as dynamic).fetchTripHistory(
        vehicleId,
        dateRange.from,
      );

      if (raw == null) return [];

      // Parse raw points into journey format
      if (raw is List) {
        return raw
            .whereType<Map<String, dynamic>>()
            .map((p) => <String, dynamic>{
                  'type': 'gps_journey',
                  'lat': p['lat'] ?? 0.0,
                  'lng': p['lng'] ?? 0.0,
                  'timestamp': p['timestamp'] ?? DateTime.now().toIso8601String(),
                })
            .toList();
      }

      return [];
    } catch (e) {
      debugPrint('⚠️ GPS journeys fetch failed: $e');
      return [];
    }
  }

  /// Fetch manual trips from local storage
  Future<List<Map<String, dynamic>>> _fetchManualTrips(
    String vehicleId,
    DateRange dateRange,
  ) async {
    try {
      final trips = await (persistentSync as dynamic)
          .getManualTrips(vehicleId, dateRange.from, dateRange.to);

      return trips ?? [];
    } catch (e) {
      debugPrint('⚠️ Manual trips fetch failed: $e');
      return [];
    }
  }

  /// Fetch analytics summary from backend
  Future<Map<String, dynamic>> _fetchAnalyticsSummary(
    String vehicleId,
    DateRange dateRange,
  ) async {
    try {
      final period = _derivePeriod(dateRange);
      return await (fleet as dynamic).fetchAnalyticsSummary(
        vehicleId: vehicleId,
        period: period,
      ) ?? {};
    } catch (e) {
      debugPrint('⚠️ Analytics fetch failed: $e');
      return {};
    }
  }

  /// Merge all data sources with conflict resolution
  List<MergedTripData> _mergeAllTrips({
    required List<Map<String, dynamic>> backendTrips,
    required List<Map<String, dynamic>> gpsJourneys,
    required List<Map<String, dynamic>> manualTrips,
    required Map<String, dynamic> analyticsSummary,
  }) {
    final result = <MergedTripData>[];

    // PRIORITY 1: Backend trips (authoritative)
    for (final trip in backendTrips) {
      result.add(MergedTripData.fromBackend(trip));
    }

    // PRIORITY 2: GPS journeys (if not overlapping with backend)
    for (final journey in gpsJourneys) {
      if (!_overlapsWithBackendTrip(journey, backendTrips)) {
        result.add(MergedTripData.fromGPSJourney(journey));
      }
    }

    // PRIORITY 3: Manual trips (if not synced to backend)
    for (final manual in manualTrips) {
      final backendId = manual['backendId'];
      if (backendId == null) {
        // Not synced to backend yet
        result.add(MergedTripData.fromManualTrip(manual));
      }
    }

    // Add analytics summary if available
    if (analyticsSummary.isNotEmpty) {
      for (final trip in result) {
        trip.analyticsSummary = analyticsSummary;
      }
    }

    // Sort by start time descending
    result.sort((a, b) => b.startTime.compareTo(a.startTime));

    return result;
  }

  /// Check if GPS journey overlaps with any backend trip
  bool _overlapsWithBackendTrip(
    Map<String, dynamic> gpsJourney,
    List<Map<String, dynamic>> backendTrips,
  ) {
    final journeyStart = _parseDateTime(gpsJourney['startTime'] ??
        gpsJourney['timestamp']);
    final journeyLat = (gpsJourney['lat'] as num?)?.toDouble() ?? 0.0;
    final journeyLng = (gpsJourney['lng'] as num?)?.toDouble() ?? 0.0;

    for (final backendTrip in backendTrips) {
      final tripStart = _parseDateTime(
        backendTrip['startTime'] ??
        backendTrip['startedAt'],
      );

      // Check if within 5 minutes and 1km of backend trip start
      final timeDiff = journeyStart.difference(tripStart).inMinutes.abs();
      final locDiff = _haversineKm(
        journeyLat,
        journeyLng,
        (backendTrip['startLat'] as num?)?.toDouble() ?? 0.0,
        (backendTrip['startLng'] as num?)?.toDouble() ?? 0.0,
      );

      if (timeDiff <= 5 && locDiff <= 1.0) {
        debugPrint('⚠️ GPS journey overlaps with backend trip');
        return true;
      }
    }

    return false;
  }

  /// Derive time period from date range
  String _derivePeriod(DateRange dateRange) {
    final diff = DateTime.now().difference(dateRange.from).inDays;
    if (diff <= 1) return 'today';
    if (diff <= 7) return 'week';
    return 'month';
  }

  /// Parse datetime from various formats
  DateTime _parseDateTime(dynamic raw) {
    if (raw == null) return DateTime.now();
    if (raw is DateTime) return raw;

    if (raw is String) {
      final iso = DateTime.tryParse(raw);
      if (iso != null) return iso.toLocal();

      final ms = int.tryParse(raw);
      if (ms != null) return _fromUnix(ms);
    }

    if (raw is num) return _fromUnix(raw.toInt());

    return DateTime.now();
  }

  DateTime _fromUnix(int timestamp) {
    if (timestamp > 1000000000000) {
      return DateTime.fromMillisecondsSinceEpoch(timestamp, isUtc: true)
          .toLocal();
    } else if (timestamp > 1000000000) {
      return DateTime.fromMillisecondsSinceEpoch(timestamp * 1000, isUtc: true)
          .toLocal();
    }
    return DateTime.now();
  }

  /// Haversine distance calculation
  static double _haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    const toRad = pi / 180;
    final dL = (lat2 - lat1) * toRad;
    final dG = (lng2 - lng1) * toRad;
    final s = sin(dL / 2);
    final t = sin(dG / 2);
    final a = s * s + cos(lat1 * toRad) * cos(lat2 * toRad) * t * t;
    return 2 * r * asin(sqrt(a));
  }
}

/// Date range for queries
class DateRange {
  final DateTime from;
  final DateTime to;

  DateRange({required this.from, required this.to});

  /// Today's date range
  factory DateRange.today() {
    final now = DateTime.now();
    return DateRange(
      from: DateTime(now.year, now.month, now.day),
      to: now,
    );
  }

  /// This week's date range
  factory DateRange.thisWeek() {
    final now = DateTime.now();
    final startOfWeek = now.subtract(Duration(days: now.weekday - 1));
    return DateRange(
      from: DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day),
      to: now,
    );
  }

  /// This month's date range
  factory DateRange.thisMonth() {
    final now = DateTime.now();
    return DateRange(
      from: DateTime(now.year, now.month, 1),
      to: now,
    );
  }

  /// Custom range
  factory DateRange.custom(DateTime from, DateTime to) {
    return DateRange(
      from: DateTime(from.year, from.month, from.day),
      to: DateTime(to.year, to.month, to.day, 23, 59, 59),
    );
  }
}

/// Merged trip data from multiple sources
class MergedTripData {
  final String id;
  final String vehicleId;
  final DateTime startTime;
  final DateTime endTime;
  final double startLat;
  final double startLng;
  final double endLat;
  final double endLng;
  final String startAddress;
  final String endAddress;
  final double distanceKm;
  final double maxSpeedKmh;
  final double avgSpeedKmh;
  final int durationMinutes;
  final int stopCount;
  final String source;  // 'backend', 'gps_journey', 'manual'
  final String? backendId;

  Map<String, dynamic>? analyticsSummary;

  MergedTripData({
    required this.id,
    required this.vehicleId,
    required this.startTime,
    required this.endTime,
    required this.startLat,
    required this.startLng,
    required this.endLat,
    required this.endLng,
    required this.startAddress,
    required this.endAddress,
    required this.distanceKm,
    required this.maxSpeedKmh,
    required this.avgSpeedKmh,
    required this.durationMinutes,
    required this.stopCount,
    required this.source,
    this.backendId,
  });

  /// Create from backend trip data
  factory MergedTripData.fromBackend(Map<String, dynamic> data) {
    return MergedTripData(
      id: data['id']?.toString() ?? data['_id']?.toString() ?? '',
      vehicleId: data['vehicleId']?.toString() ?? '',
      startTime: _parseTime(data['startTime'] ?? data['startedAt']),
      endTime: _parseTime(data['endTime'] ?? data['endedAt']),
      startLat: (data['startLat'] as num?)?.toDouble() ?? 0.0,
      startLng: (data['startLng'] as num?)?.toDouble() ?? 0.0,
      endLat: (data['endLat'] as num?)?.toDouble() ?? 0.0,
      endLng: (data['endLng'] as num?)?.toDouble() ?? 0.0,
      startAddress: data['startAddress']?.toString() ?? '',
      endAddress: data['endAddress']?.toString() ?? '',
      distanceKm: (data['distanceKm'] as num?)?.toDouble() ?? 0.0,
      maxSpeedKmh: (data['maxSpeedKmh'] as num?)?.toDouble() ?? 0.0,
      avgSpeedKmh: (data['avgSpeedKmh'] as num?)?.toDouble() ?? 0.0,
      durationMinutes: (data['durationMinutes'] as num?)?.toInt() ?? 0,
      stopCount: (data['stopCount'] as num?)?.toInt() ?? 0,
      source: 'backend',
      backendId: data['_id']?.toString() ?? data['backendId']?.toString(),
    );
  }

  /// Create from GPS journey
  factory MergedTripData.fromGPSJourney(Map<String, dynamic> data) {
    return MergedTripData(
      id: data['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(),
      vehicleId: data['vehicleId']?.toString() ?? '',
      startTime: _parseTime(data['startTime'] ?? data['timestamp']),
      endTime: _parseTime(data['endTime'] ?? data['timestamp']),
      startLat: (data['startLat'] as num?)?.toDouble() ?? (data['lat'] as num?)?.toDouble() ?? 0.0,
      startLng: (data['startLng'] as num?)?.toDouble() ?? (data['lng'] as num?)?.toDouble() ?? 0.0,
      endLat: (data['endLat'] as num?)?.toDouble() ?? (data['lat'] as num?)?.toDouble() ?? 0.0,
      endLng: (data['endLng'] as num?)?.toDouble() ?? (data['lng'] as num?)?.toDouble() ?? 0.0,
      startAddress: data['startAddress']?.toString() ?? '',
      endAddress: data['endAddress']?.toString() ?? '',
      distanceKm: (data['distanceKm'] as num?)?.toDouble() ?? 0.0,
      maxSpeedKmh: (data['maxSpeedKmh'] as num?)?.toDouble() ?? 0.0,
      avgSpeedKmh: (data['avgSpeedKmh'] as num?)?.toDouble() ?? 0.0,
      durationMinutes: (data['durationMinutes'] as num?)?.toInt() ?? 0,
      stopCount: (data['stopCount'] as num?)?.toInt() ?? 0,
      source: 'gps_journey',
    );
  }

  /// Create from manual trip
  factory MergedTripData.fromManualTrip(Map<String, dynamic> data) {
    return MergedTripData(
      id: data['id']?.toString() ?? '',
      vehicleId: data['vehicleId']?.toString() ?? '',
      startTime: _parseTime(data['startTime']),
      endTime: _parseTime(data['endTime']),
      startLat: (data['startLat'] as num?)?.toDouble() ?? 0.0,
      startLng: (data['startLng'] as num?)?.toDouble() ?? 0.0,
      endLat: (data['endLat'] as num?)?.toDouble() ?? 0.0,
      endLng: (data['endLng'] as num?)?.toDouble() ?? 0.0,
      startAddress: data['startAddress']?.toString() ?? '',
      endAddress: data['endAddress']?.toString() ?? '',
      distanceKm: (data['distanceKm'] as num?)?.toDouble() ?? 0.0,
      maxSpeedKmh: (data['maxSpeedKmh'] as num?)?.toDouble() ?? 0.0,
      avgSpeedKmh: (data['avgSpeedKmh'] as num?)?.toDouble() ?? 0.0,
      durationMinutes: (data['durationMinutes'] as num?)?.toInt() ?? 0,
      stopCount: (data['stopCount'] as num?)?.toInt() ?? 0,
      source: 'manual',
      backendId: data['backendId']?.toString(),
    );
  }

  static DateTime _parseTime(dynamic raw) {
    if (raw == null) return DateTime.now();
    if (raw is DateTime) return raw;
    if (raw is String) {
      final iso = DateTime.tryParse(raw);
      if (iso != null) return iso.toLocal();
      final ms = int.tryParse(raw);
      if (ms != null) {
        if (ms > 1000000000000) {
          return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
        } else if (ms > 1000000000) {
          return DateTime.fromMillisecondsSinceEpoch(ms * 1000, isUtc: true).toLocal();
        }
      }
    }
    if (raw is num) {
      if (raw > 1000000000000) {
        return DateTime.fromMillisecondsSinceEpoch(raw.toInt(), isUtc: true).toLocal();
      } else if (raw > 1000000000) {
        return DateTime.fromMillisecondsSinceEpoch(raw.toInt() * 1000, isUtc: true).toLocal();
      }
    }
    return DateTime.now();
  }

  String get durationStr {
    if (durationMinutes < 60) return '${durationMinutes}m';
    final h = durationMinutes ~/ 60;
    final m = durationMinutes % 60;
    return m == 0 ? '${h}h' : '${h}h ${m}m';
  }

  String get distanceStr =>
      distanceKm >= 1
          ? '${distanceKm.toStringAsFixed(1)} km'
          : '${(distanceKm * 1000).toStringAsFixed(0)} m';

  String get sourceLabel {
    switch (source) {
      case 'backend':
        return '🌐 Server Data';
      case 'gps_journey':
        return '📍 GPS Journey';
      case 'manual':
        return '✏️ Manual Trip';
      default:
        return 'Unknown';
    }
  }
}