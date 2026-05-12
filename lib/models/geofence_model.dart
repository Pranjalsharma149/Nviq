import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'dart:math' as math;

enum GeofenceType {
  circle,
  polygon,
}

enum GeofenceStatus {
  active,
  inactive,
  triggered,
}

enum GeofenceAlertType {
  entry,
  exit,
  both,
}

class GeofencePoint {
  final double latitude;
  final double longitude;

  const GeofencePoint({
    required this.latitude,
    required this.longitude,
  });

  LatLng toLatLng() => LatLng(latitude, longitude);

  Map<String, dynamic> toJson() => {
        'lat': latitude,
        'lng': longitude,
      };

  factory GeofencePoint.fromJson(Map<String, dynamic> j) => GeofencePoint(
        latitude: (j['lat'] as num).toDouble(),
        longitude: (j['lng'] as num).toDouble(),
      );
}

class GeofenceModel {
  final String id;
  final String name;
  final String vehicleId;

  // Type — defaults to circle so all existing data stays valid
  final GeofenceType type;

  // Circle fields (unchanged names for full backward compat)
  final double latitude;
  final double longitude;
  final double radiusMeters;

  // Polygon fields — null for circle geofences
  final List<GeofencePoint>? polygonPoints;

  // Common fields
  final GeofenceAlertType alertType;
  final GeofenceStatus status;
  final DateTime createdAt;
  final DateTime? triggeredAt;
  final bool notificationsEnabled;

  GeofenceModel({
    required this.id,
    required this.name,
    required this.vehicleId,
    this.type = GeofenceType.circle,
    required this.latitude,
    required this.longitude,
    required this.radiusMeters,
    this.polygonPoints,
    required this.alertType,
    required this.status,
    required this.createdAt,
    this.triggeredAt,
    this.notificationsEnabled = true,
  });

  // ── Aliases used by live_tracking_screen.dart ─────────────────────────────
  double? get centerLat => latitude;
  double? get centerLng => longitude;
  double? get radius => radiusMeters;

  // ── Inside check ──────────────────────────────────────────────────────────
  bool isVehicleInside(double lat, double lng) {
    if (type == GeofenceType.polygon) {
      final pts = polygonPoints;
      if (pts == null || pts.length < 3) return false;
      return _pointInPolygon(lat, lng, pts);
    }
    // Default: circle
    const earthRadiusMeters = 6371000.0;
    final dLat = (lat - latitude) * math.pi / 180;
    final dLng = (lng - longitude) * math.pi / 180;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(latitude * math.pi / 180) *
            math.cos(lat * math.pi / 180) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final distance = earthRadiusMeters * 2 * math.asin(math.sqrt(a));
    return distance <= radiusMeters;
  }

  static bool _pointInPolygon(
      double lat, double lng, List<GeofencePoint> pts) {
    bool inside = false;
    int j = pts.length - 1;
    for (int i = 0; i < pts.length; i++) {
      final xi = pts[i].longitude;
      final yi = pts[i].latitude;
      final xj = pts[j].longitude;
      final yj = pts[j].latitude;
      if (((yi > lat) != (yj > lat)) &&
          (lng < (xj - xi) * (lat - yi) / (yj - yi) + xi)) {
        inside = !inside;
      }
      j = i;
    }
    return inside;
  }

  // ── Map helpers ───────────────────────────────────────────────────────────
  LatLng get center => LatLng(latitude, longitude);

  Circle get mapCircle => Circle(
        circleId: CircleId(id),
        center: center,
        radius: radiusMeters,
        fillColor: status == GeofenceStatus.triggered
            ? const Color(0xFFFF4F6A).withOpacity(0.2)
            : const Color(0xFF4F8EF7).withOpacity(0.1),
        strokeColor: status == GeofenceStatus.triggered
            ? const Color(0xFFFF4F6A)
            : const Color(0xFF4F8EF7),
        strokeWidth: 2,
      );

  // ── Serialization ─────────────────────────────────────────────────────────
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'vehicleId': vehicleId,
        'type': type.name,
        'latitude': latitude,
        'longitude': longitude,
        'radiusMeters': radiusMeters,
        'polygonPoints': polygonPoints?.map((p) => p.toJson()).toList(),
        'alertType': alertType.name,
        'status': status.name,
        'createdAt': createdAt.toIso8601String(),
        'triggeredAt': triggeredAt?.toIso8601String(),
        'notificationsEnabled': notificationsEnabled,
      };

  factory GeofenceModel.fromJson(Map<String, dynamic> json) {
    final typeStr = json['type'] as String?;
    final type = typeStr != null
        ? GeofenceType.values.byName(typeStr)
        : GeofenceType.circle; // old data without 'type' → circle

    final rawPts = json['polygonPoints'] as List<dynamic>?;
    final polygonPoints = rawPts
        ?.map((e) => GeofencePoint.fromJson(e as Map<String, dynamic>))
        .toList();

    return GeofenceModel(
      id: json['id'] as String,
      name: json['name'] as String,
      vehicleId: json['vehicleId'] as String,
      type: type,
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      radiusMeters: (json['radiusMeters'] as num?)?.toDouble() ?? 200.0,
      polygonPoints: polygonPoints,
      alertType: GeofenceAlertType.values
          .byName(json['alertType'] as String? ?? 'both'),
      status: GeofenceStatus.values
          .byName(json['status'] as String? ?? 'active'),
      createdAt: DateTime.parse(json['createdAt'] as String),
      triggeredAt: json['triggeredAt'] != null
          ? DateTime.parse(json['triggeredAt'] as String)
          : null,
      notificationsEnabled:
          json['notificationsEnabled'] as bool? ?? true,
    );
  }

  // ── copyWith ──────────────────────────────────────────────────────────────
  GeofenceModel copyWith({
    String? id,
    String? name,
    String? vehicleId,
    GeofenceType? type,
    double? latitude,
    double? longitude,
    double? radiusMeters,
    List<GeofencePoint>? polygonPoints,
    GeofenceAlertType? alertType,
    GeofenceStatus? status,
    DateTime? createdAt,
    DateTime? triggeredAt,
    bool? notificationsEnabled,
  }) =>
      GeofenceModel(
        id: id ?? this.id,
        name: name ?? this.name,
        vehicleId: vehicleId ?? this.vehicleId,
        type: type ?? this.type,
        latitude: latitude ?? this.latitude,
        longitude: longitude ?? this.longitude,
        radiusMeters: radiusMeters ?? this.radiusMeters,
        polygonPoints: polygonPoints ?? this.polygonPoints,
        alertType: alertType ?? this.alertType,
        status: status ?? this.status,
        createdAt: createdAt ?? this.createdAt,
        triggeredAt: triggeredAt ?? this.triggeredAt,
        notificationsEnabled:
            notificationsEnabled ?? this.notificationsEnabled,
      );
}