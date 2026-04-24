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
    if (v.speed > 5) return 'MOVING';
    if (v.speed > 0) return 'IDLE';
    return 'PARKED';
  }

  String _escape(String v) {
    if (v.contains(',') || v.contains('"') || v.contains('\n')) {
      return '"${v.replaceAll('"', '""')}"';
    }
    return v;
  }

  /// ✅ NULL SAFE validation
  bool _validCoords(double? lat, double? lng) {
    if (lat == null || lng == null) return false;
    if (lat == 0.0 && lng == 0.0) return false;
    return true;
  }

  // ─────────────────────────────────────────────
  // CSV EXPORT
  // ─────────────────────────────────────────────
  Future<String> exportVehiclesToCSV(List<VehicleModel> vehicles) async {
    final buf = StringBuffer();

    buf.writeln(
      'ID,Name,Reg,Driver,Lat,Lng,Speed(km/h),Heading,Status,Online,Fuel(%),Battery(%),Last Update,Location'
    );

    for (final v in vehicles) {
      final lat = v.lat;
      final lng = v.lng;

      // ✅ Skip invalid GPS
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
        '${(v.batteryLevel ?? 0).toStringAsFixed(0)},'
        '${_formatDate(v.lastUpdate)},'
        '${_escape(v.formattedLocation)}',
      );
    }

    return buf.toString();
  }

  // ─────────────────────────────────────────────
  // CSV SHARE
  // ─────────────────────────────────────────────
  Future<void> exportAndShareCSV(List<VehicleModel> vehicles) async {
    if (vehicles.isEmpty) return;

    final csv = await exportVehiclesToCSV(vehicles);

    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/fleet_export_${DateTime.now().millisecondsSinceEpoch}.csv',
    );

    await file.writeAsString(csv);

    await Share.shareXFiles(
      [XFile(file.path)],
      text: '🚀 Fleet GPS Data Export',
    );
  }

  // ─────────────────────────────────────────────
  // EXCEL EXPORT
  // ─────────────────────────────────────────────
  Future<void> exportVehiclesToExcel(List<VehicleModel> vehicles) async {
    if (vehicles.isEmpty) return;

    final excel = Excel.createExcel();
    final sheet = excel['Fleet'];

    // HEADER
    sheet.appendRow([
      TextCellValue('ID'),
      TextCellValue('Name'),
      TextCellValue('Reg No'),
      TextCellValue('Driver'),
      TextCellValue('Latitude'),
      TextCellValue('Longitude'),
      TextCellValue('Speed'),
      TextCellValue('Heading'),
      TextCellValue('Status'),
      TextCellValue('Online'),
      TextCellValue('Fuel %'),
      TextCellValue('Battery %'),
      TextCellValue('Last Update'),
      TextCellValue('Location'),
    ]);

    for (final v in vehicles) {
      final lat = v.lat;
      final lng = v.lng;

      // ✅ Skip invalid GPS
      if (!_validCoords(lat, lng)) continue;

      final safeLat = lat!;
      final safeLng = lng!;

      sheet.appendRow([
        TextCellValue(v.id),
        TextCellValue(v.name),
        TextCellValue(v.vehicleReg ?? ''),
        TextCellValue(v.pocName ?? ''),
        DoubleCellValue(safeLat),
        DoubleCellValue(safeLng),
        DoubleCellValue(v.speed),
        DoubleCellValue(v.heading),
        TextCellValue(_formatStatus(v)),
        TextCellValue(v.isOnline ? 'YES' : 'NO'),
        DoubleCellValue(v.fuel),
        DoubleCellValue(v.batteryLevel ?? 0),
        TextCellValue(_formatDate(v.lastUpdate)),
        TextCellValue(v.formattedLocation),
      ]);
    }

    final bytes = excel.encode();
    if (bytes == null) throw Exception('Excel encoding failed');

    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}/fleet_export_${DateTime.now().millisecondsSinceEpoch}.xlsx',
    );

    await file.writeAsBytes(bytes);

    await Share.shareXFiles(
      [XFile(file.path)],
      text: '📊 Fleet GPS Excel Export',
    );
  }

  void dispose() {}
}