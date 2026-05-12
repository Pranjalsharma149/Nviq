// lib/services/export_service.dart
//
// ✅ FINAL VERSION — ERROR FREE + NULL SAFE
// ✅ CSV + Excel export
// ✅ Skips invalid GPS (null / 0,0)
// ✅ Clean status formatting
// ✅ Safe for production

import 'dart:io';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:excel/excel.dart';

import '../models/vehicle_model.dart';

class ExportService {

  // ─────────────────────────────────────────────
  // FORMATTERS
  // ─────────────────────────────────────────────

  String _formatDate(DateTime d) =>
      DateFormat('yyyy-MM-dd HH:mm:ss').format(d.toLocal());

  String _formatStatus(VehicleModel v) {
    if (!v.isOnline) return 'OFFLINE';
    if (v.speed > 5)  return 'MOVING';
    if (v.speed > 0)  return 'IDLE';
    return 'PARKED';
  }

  /// Wraps value in quotes if it contains commas, quotes, or newlines.
  String _escape(String v) {
    if (v.contains(',') || v.contains('"') || v.contains('\n')) {
      return '"${v.replaceAll('"', '""')}"';
    }
    return v;
  }

  /// ✅ NULL SAFE coordinate validation — rejects null and 0,0
  bool _validCoords(double? lat, double? lng) {
    if (lat == null || lng == null) return false;
    if (lat == 0.0 && lng == 0.0)  return false;
    return true;
  }

  // ─────────────────────────────────────────────
  // CSV EXPORT — returns raw CSV string
  // ─────────────────────────────────────────────

  Future<String> exportVehiclesToCSV(List<VehicleModel> vehicles) async {
    final buf = StringBuffer();

    // Header row
    buf.writeln(
      'ID,'
      'Name,'
      'Reg No,'
      'Driver,'
      'Latitude,'
      'Longitude,'
      'Speed (km/h),'
      'Heading,'
      'Status,'
      'Online,'
      'Fuel (%),'
      'Battery (V),'
      'Last Update,'
      'Location',
    );

    for (final v in vehicles) {
      final lat = v.lat;
      final lng = v.lng;

      // ✅ Skip vehicles with invalid / missing GPS
      if (!_validCoords(lat, lng)) continue;

      final safeLat = lat!;
      final safeLng = lng!;

      buf.writeln(
        '${_escape(v.id)},'
        '${_escape(v.name)},'
        '${_escape(v.vehicleReg ?? '')},'
        '${_escape(v.pocName ?? '')},'
        '$safeLat,'
        '$safeLng,'
        '${v.speed.toStringAsFixed(1)},'
        '${v.heading.toStringAsFixed(0)},'
        '${_formatStatus(v)},'
        '${v.isOnline ? "YES" : "NO"},'
        '${v.fuel.toStringAsFixed(0)},'
        '${(v.batteryVoltage ?? v.batteryLevel ?? 0).toStringAsFixed(2)},'
        '${_formatDate(v.lastUpdate)},'
        '${_escape(_resolveLocation(v))}',
      );
    }

    return buf.toString();
  }

  // ─────────────────────────────────────────────
  // LOCATION RESOLVER
  // Same priority chain used in the dashboard card
  // ─────────────────────────────────────────────

  String _resolveLocation(VehicleModel v) {
    // 1. Nominatim live address (set by geocoder)
    final live = v.liveAddress;
    if (live != null && live.trim().isNotEmpty &&
        live != 'Unknown location') {
      return live;
    }

    // 2. Backend formattedLocationStr
    final fls = v.formattedLocationStr;
    if (fls != null && fls.trim().isNotEmpty &&
        !_isCoordString(fls) && fls != 'Unknown location') {
      return fls;
    }

    // 3. formattedLocation (legacy getter)
    final fl = v.formattedLocation;
    if (fl.isNotEmpty && !_isCoordString(fl) &&
        fl != 'Unknown location' && fl.length >= 10) {
      return fl;
    }

    // 4. lastKnownLocation.address
    final lklAddr = v.lastKnownLocation?.address;
    if (lklAddr != null && lklAddr.trim().isNotEmpty &&
        !_isCoordString(lklAddr) &&
        lklAddr != 'Unknown location' &&
        lklAddr.length >= 10) {
      return lklAddr;
    }

    // 5. Raw coordinate string
    final lat = v.displayLat ?? v.lat;
    final lng = v.displayLng ?? v.lng;
    if (lat != null && lng != null && lat != 0.0 && lng != 0.0) {
      return '${lat.toStringAsFixed(6)}, ${lng.toStringAsFixed(6)}';
    }

    return 'Location unavailable';
  }

  static bool _isCoordString(String s) =>
      RegExp(r'^-?\d+\.\d+\s*,\s*-?\d+\.\d+$').hasMatch(s.trim());

  // ─────────────────────────────────────────────
  // CSV SHARE — writes to temp file then shares
  // ─────────────────────────────────────────────

  Future<void> exportAndShareCSV(List<VehicleModel> vehicles) async {
    if (vehicles.isEmpty) return;

    final csv = await exportVehiclesToCSV(vehicles);

    final dir  = await getTemporaryDirectory();
    final ts   = DateTime.now().millisecondsSinceEpoch;
    final file = File('${dir.path}/fleet_export_$ts.csv');

    await file.writeAsString(csv);

    await Share.shareXFiles(
      [XFile(file.path)],
      text: '🚀 Fleet GPS Data Export — ${_formatDate(DateTime.now())}',
    );
  }

  // ─────────────────────────────────────────────
  // EXCEL EXPORT — writes .xlsx then shares
  // ─────────────────────────────────────────────

  Future<void> exportVehiclesToExcel(List<VehicleModel> vehicles) async {
    if (vehicles.isEmpty) return;

    final excel = Excel.createExcel();

    // Remove the default 'Sheet1' if it exists
    excel.delete('Sheet1');

    final sheet = excel['Fleet Data'];

    // ── Header row ───────────────────────────────────────────────────────────
    final headers = [
      'ID', 'Name', 'Reg No', 'Driver',
      'Latitude', 'Longitude',
      'Speed (km/h)', 'Heading',
      'Status', 'Online',
      'Fuel (%)', 'Battery (V)',
      'Last Update', 'Location',
    ];

    sheet.appendRow(headers.map((h) => TextCellValue(h)).toList());

    // ── Data rows ────────────────────────────────────────────────────────────
    for (final v in vehicles) {
      final lat = v.lat;
      final lng = v.lng;

      // ✅ Skip vehicles with invalid / missing GPS
      if (!_validCoords(lat, lng)) continue;

      final safeLat = lat!;
      final safeLng = lng!;

      sheet.appendRow([
        TextCellValue(v.id),
        TextCellValue(v.name),
        TextCellValue(v.vehicleReg ?? ''),
        TextCellValue(v.pocName    ?? ''),
        DoubleCellValue(safeLat),
        DoubleCellValue(safeLng),
        DoubleCellValue(v.speed),
        DoubleCellValue(v.heading),
        TextCellValue(_formatStatus(v)),
        TextCellValue(v.isOnline ? 'YES' : 'NO'),
        DoubleCellValue(v.fuel),
        DoubleCellValue(v.batteryVoltage ?? v.batteryLevel ?? 0),
        TextCellValue(_formatDate(v.lastUpdate)),
        TextCellValue(_resolveLocation(v)),
      ]);
    }

    // ── Encode & share ───────────────────────────────────────────────────────
    final bytes = excel.encode();
    if (bytes == null) throw Exception('Excel encoding failed');

    final dir  = await getTemporaryDirectory();
    final ts   = DateTime.now().millisecondsSinceEpoch;
    final file = File('${dir.path}/fleet_export_$ts.xlsx');

    await file.writeAsBytes(bytes);

    await Share.shareXFiles(
      [XFile(file.path)],
      text: '📊 Fleet GPS Excel Export — ${_formatDate(DateTime.now())}',
    );
  }

  // ─────────────────────────────────────────────
  // CLEANUP
  // ─────────────────────────────────────────────

  void dispose() {}
}