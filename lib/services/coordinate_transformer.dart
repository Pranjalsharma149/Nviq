// lib/services/coordinate_transformer.dart
//
// WanWay GPS tracker coordinate handling.
//
// ─── IMPORTANT — READ BEFORE CHANGING ───────────────────────────────────────
// WanWay devices encode positions in GCJ-02 internally, but WanWay's own
// backend (IOPGPS / api.wanwaytech.com) converts GCJ-02 → WGS-84 *before*
// sending data to third-party apps via their API.
//
// Therefore, coordinates that arrive at this app are already in WGS-84.
// Applying another GCJ-02 → WGS-84 pass on top of WGS-84 input produces a
// spurious 2–3 km south-west offset (the sign of the correction is wrong).
//
// The [transformWanWayCoordinates] method is kept for forward-compatibility:
// if Anthropic ever switches to a raw-socket / direct-device integration that
// bypasses WanWay's backend, set [rawGcj02Input] = true and the full
// iterative inverse transform will be applied.
// ─────────────────────────────────────────────────────────────────────────────

import 'dart:math';

/// Result object returned by [CoordinateTransformer.transformWanWayCoordinates].
class CoordinateTransformResult {
  /// Original, untouched values received from the server.
  final double originalLat;
  final double originalLng;

  /// Corrected WGS-84 values.
  /// Equal to [originalLat]/[originalLng] when [isTransformed] is false.
  final double correctedLat;
  final double correctedLng;

  /// True when a GCJ-02 → WGS-84 correction was actually applied.
  /// Will be false for normal WanWay API usage (server already sends WGS-84).
  final bool isTransformed;

  /// Approximate distance in kilometres between original and corrected point.
  /// null when no transform was applied.
  final double? offsetKm;

  /// Human-readable region tag used for debug logging.
  final String? region;

  const CoordinateTransformResult({
    required this.originalLat,
    required this.originalLng,
    required this.correctedLat,
    required this.correctedLng,
    required this.isTransformed,
    this.offsetKm,
    this.region,
  });

  @override
  String toString() =>
      'CoordinateTransformResult('
      'original=$originalLat,$originalLng '
      'corrected=$correctedLat,$correctedLng '
      'transformed=$isTransformed '
      'offsetKm=${offsetKm?.toStringAsFixed(3)} '
      'region=$region)';
}

class CoordinateTransformer {
  // ── WGS-84 ellipsoid constants ─────────────────────────────────────────────
  static const double _a  = 6378245.0;
  static const double _ee = 0.00669342162296594323;
  static const double _pi = 3.1415926535897932384626;

  // =========================================================================
  //  Public entry point
  // =========================================================================

  /// Returns a [CoordinateTransformResult] for the given [latitude]/[longitude].
  ///
  /// [rawGcj02Input] — set to `true` ONLY when coordinates come directly from
  /// the device (raw socket / GPRS passthrough) and have NOT been converted by
  /// WanWay's backend.  For all normal WanWay API calls leave this `false`
  /// (the default) so that already-correct WGS-84 coordinates are passed
  /// through untouched.
  CoordinateTransformResult transformWanWayCoordinates({
    required double latitude,
    required double longitude,
    bool rawGcj02Input = false,   // ← KEY FLAG: false = WanWay API (WGS-84 already)
  }) {
    if (!_isValidWgs84(latitude, longitude)) {
      return CoordinateTransformResult(
        originalLat:   latitude,
        originalLng:   longitude,
        correctedLat:  latitude,
        correctedLng:  longitude,
        isTransformed: false,
        region:        'invalid',
      );
    }

    final region = _detectRegion(latitude, longitude);

    // ── Normal path: WanWay API already returns WGS-84 ──────────────────────
    // Do NOT apply any transform. Return coordinates as-is.
    if (!rawGcj02Input) {
      return CoordinateTransformResult(
        originalLat:   latitude,
        originalLng:   longitude,
        correctedLat:  latitude,
        correctedLng:  longitude,
        isTransformed: false,
        region:        region,
      );
    }

    // ── Raw-device path: apply GCJ-02 → WGS-84 iterative inverse ────────────
    final wgs    = _gcj02ToWgs84(latitude, longitude);
    final offset = _haversineKm(latitude, longitude, wgs[0], wgs[1]);

    // Sanity: GCJ-02 offset in Asia is 100 m – 1 km; reject if implausible.
    if (offset < 0.05 || offset > 2.0) {
      return CoordinateTransformResult(
        originalLat:   latitude,
        originalLng:   longitude,
        correctedLat:  latitude,
        correctedLng:  longitude,
        isTransformed: false,
        offsetKm:      offset,
        region:        region,
      );
    }

    return CoordinateTransformResult(
      originalLat:   latitude,
      originalLng:   longitude,
      correctedLat:  wgs[0],
      correctedLng:  wgs[1],
      isTransformed: true,
      offsetKm:      offset,
      region:        region,
    );
  }

  // =========================================================================
  //  GCJ-02 → WGS-84  (iterative inverse)
  // =========================================================================

  List<double> _gcj02ToWgs84(double gcjLat, double gcjLng) {
    double wgsLat = gcjLat;
    double wgsLng = gcjLng;

    for (int i = 0; i < 10; i++) {
      final delta = _wgs84ToGcj02Delta(wgsLat, wgsLng);
      final dLat  = gcjLat - (wgsLat + delta[0]);
      final dLng  = gcjLng - (wgsLng + delta[1]);
      wgsLat += dLat;
      wgsLng += dLng;
      if (dLat.abs() < 1e-9 && dLng.abs() < 1e-9) break;
    }

    return [wgsLat, wgsLng];
  }

  List<double> _wgs84ToGcj02Delta(double lat, double lng) {
    double dLat = _transformLat(lng - 105.0, lat - 35.0);
    double dLng = _transformLng(lng - 105.0, lat - 35.0);

    final radLat    = lat / 180.0 * _pi;
    final magic     = sin(radLat);
    final magicSq   = 1 - _ee * magic * magic;
    final sqrtMagic = sqrt(magicSq);

    dLat = (dLat * 180.0) / ((_a * (1 - _ee)) / (magicSq * sqrtMagic) * _pi);
    dLng = (dLng * 180.0) / (_a / sqrtMagic * cos(radLat) * _pi);

    return [dLat, dLng];
  }

  double _transformLat(double x, double y) {
    double ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y +
        0.1 * x * y + 0.2 * sqrt(x.abs());
    ret += (20.0 * sin(6.0 * x * _pi) + 20.0 * sin(2.0 * x * _pi)) * 2.0 / 3.0;
    ret += (20.0 * sin(y * _pi) + 40.0 * sin(y / 3.0 * _pi)) * 2.0 / 3.0;
    ret += (160.0 * sin(y / 12.0 * _pi) + 320.0 * sin(y * _pi / 30.0)) * 2.0 / 3.0;
    return ret;
  }

  double _transformLng(double x, double y) {
    double ret = 300.0 + x + 2.0 * y + 0.1 * x * x +
        0.1 * x * y + 0.1 * sqrt(x.abs());
    ret += (20.0 * sin(6.0 * x * _pi) + 20.0 * sin(2.0 * x * _pi)) * 2.0 / 3.0;
    ret += (20.0 * sin(x * _pi) + 40.0 * sin(x / 3.0 * _pi)) * 2.0 / 3.0;
    ret += (150.0 * sin(x / 12.0 * _pi) + 300.0 * sin(x / 30.0 * _pi)) * 2.0 / 3.0;
    return ret;
  }

  // =========================================================================
  //  Helpers
  // =========================================================================

  bool _isValidWgs84(double lat, double lng) =>
      lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180;

  String _detectRegion(double lat, double lng) {
    if (lat >= 6.0  && lat <= 37.0 && lng >= 68.0  && lng <= 97.5)  return 'India';
    if (lat >= 17.0 && lat <= 54.0 && lng >= 73.0  && lng <= 135.0) return 'China';
    if (lat >= -10.0 && lat <= 28.0 && lng >= 92.0 && lng <= 141.0) return 'SEAsia';
    if (lat >= 12.0 && lat <= 42.0 && lng >= 35.0  && lng <= 68.0)  return 'MiddleEast';
    if (lat >= 34.0 && lat <= 72.0 && lng >= -25.0 && lng <= 45.0)  return 'Europe';
    return 'Other';
  }

  double _haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const r    = 6371.0;
    final dLat = _deg2rad(lat2 - lat1);
    final dLng = _deg2rad(lng2 - lng1);
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(_deg2rad(lat1)) * cos(_deg2rad(lat2)) *
            sin(dLng / 2) * sin(dLng / 2);
    return r * 2 * atan2(sqrt(a), sqrt(1 - a));
  }

  double _deg2rad(double deg) => deg * (_pi / 180.0);
}