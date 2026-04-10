import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:provider/provider.dart';

import '../providers/fleet_provider.dart';
import '../models/vehicle_model.dart';
import 'vehicle_list_screen.dart';
import 'live_tracking_screen.dart';
import 'profile_screen.dart';
import 'settings_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Vehicle Type Definition — 8 types with icons & accent colors
// ─────────────────────────────────────────────────────────────────────────────

class VehicleTypeOption {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const VehicleTypeOption({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });
}

const List<VehicleTypeOption> kVehicleTypes = [
  VehicleTypeOption(
    label: 'Car',
    value: 'car',
    icon: Icons.directions_car_rounded,
    color: Color(0xff3b82f6),
  ),
  VehicleTypeOption(
    label: 'Truck',
    value: 'truck',
    icon: Icons.local_shipping_rounded,
    color: Color(0xfff59e0b),
  ),
  VehicleTypeOption(
    label: 'Bike',
    value: 'bike',
    icon: Icons.two_wheeler_rounded,
    color: Color(0xff10b981),
  ),
  VehicleTypeOption(
    label: 'Auto',
    value: 'auto',
    icon: Icons.electric_rickshaw_rounded,
    color: Color(0xffa855f7),
  ),
  VehicleTypeOption(
    label: 'Bus',
    value: 'bus',
    icon: Icons.directions_bus_rounded,
    color: Color(0xffef4444),
  ),
  VehicleTypeOption(
    label: 'Van',
    value: 'van',
    icon: Icons.airport_shuttle_rounded,
    color: Color(0xff06b6d4),
  ),
  VehicleTypeOption(
    label: 'Ambulance',
    value: 'ambulance',
    icon: Icons.emergency_rounded,
    color: Color(0xffff4d4d),
  ),
  VehicleTypeOption(
    label: 'Tractor',
    value: 'tractor',
    icon: Icons.agriculture_rounded,
    color: Color(0xff84cc16),
  ),
];

// ─────────────────────────────────────────────────────────────────────────────
// Helper — resolve icon & color from vehicle type string
// ─────────────────────────────────────────────────────────────────────────────

IconData vehicleIcon(String type) {
  return kVehicleTypes
      .firstWhere(
        (v) => v.value == type.toLowerCase(),
        orElse: () => kVehicleTypes.first,
      )
      .icon;
}

Color vehicleColor(String type) {
  return kVehicleTypes
      .firstWhere(
        (v) => v.value == type.toLowerCase(),
        orElse: () => kVehicleTypes.first,
      )
      .color;
}

// ─────────────────────────────────────────────────────────────────────────────
// DashboardScreen
// ─────────────────────────────────────────────────────────────────────────────

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  // ── Theme ──────────────────────────────────────────────────────────────────
  static const Color bgColor       = Color(0xff08080c);
  static const Color cardColor     = Color(0xff12121e);
  static const Color accentBlue    = Color(0xff3b82f6);
  static const Color statusGreen   = Color(0xff10b981);
  static const Color gradientStart = Color(0xff1e3a8a);
  static const Color gradientEnd   = Color(0xff3b82f6);

  // ── Export ─────────────────────────────────────────────────────────────────
  Future<void> _exportWeeklyReport() async {
    try {
      final fleet = Provider.of<FleetProvider>(context, listen: false);

      String csv = 'NVIQ Fleet Tracking Report\n\n';
      csv += 'Summary,Date,Trips,Distance(km),Avg Speed(km/h)\n';
      csv +=
          'Today,${DateTime.now().toString().split(' ')[0]},${fleet.totalTrips},'
          '${fleet.totalDistance.toStringAsFixed(1)},${fleet.avgSpeed.toStringAsFixed(1)}\n\n';

      csv += '\nVehicle Status:\n';
      csv += 'Vehicle No,Driver/POC,Contact,Type,Status,Speed,Fuel,Location\n';

      for (final v in fleet.vehicles) {
        csv +=
            '${v.vehicleReg ?? "N/A"},'
            '${v.pocName ?? "N/A"},'
            '${v.pocContact ?? "N/A"},'
            '${v.type},'
            '${v.status},'
            '${v.speed.toStringAsFixed(0)} km/h,'
            '${v.fuel.toStringAsFixed(0)}%,'
            '${v.location ?? "Unknown"}\n';
      }

      csv += '\nTotal Vehicles: ${fleet.totalVehicles}\n';
      csv += 'Live Vehicles: ${fleet.liveVehicles}\n';
      csv += 'Alerts: ${fleet.alertCount}\n';

      final dir  = await getTemporaryDirectory();
      final path =
          '${dir.path}/NVIQ_Fleet_Report_${DateTime.now().millisecondsSinceEpoch}.csv';
      final file = File(path);
      await file.writeAsString(csv);

      await Share.shareXFiles([XFile(path)], text: 'NVIQ Fleet Report');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    }
  }

  // ── Add Vehicle Sheet ───────────────────────────────────────────────────────
  void _showAddVehicleSheet() {
    final vehicleNumberCtrl = TextEditingController();
    final pocNameCtrl       = TextEditingController();
    final pocContactCtrl    = TextEditingController();
    String selectedType     = 'car';
    bool   isSubmitting     = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) {
          final selectedOption = kVehicleTypes.firstWhere(
            (v) => v.value == selectedType,
            orElse: () => kVehicleTypes.first,
          );

          return Container(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
              left: 20,
              right: 20,
              top: 20,
            ),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
              border: Border.all(color: Colors.white.withOpacity(0.05)),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Handle ──────────────────────────────────────────────
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white10,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // ── Title ───────────────────────────────────────────────
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [gradientStart, gradientEnd],
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.add_circle, color: Colors.white, size: 26),
                      ),
                      const SizedBox(width: 14),
                      Text(
                        'Register Vehicle',
                        style: GoogleFonts.poppins(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),

                  // ── Field 1: Vehicle Number ─────────────────────────────
                  _buildPopupTextField(
                    'Vehicle Number (e.g. DL01AB1234)',
                    vehicleNumberCtrl,
                    Icons.pin_rounded,
                  ),
                  const SizedBox(height: 14),

                  // ── Field 2: POC / Driver Name ──────────────────────────
                  _buildPopupTextField(
                    'Driver / POC Name',
                    pocNameCtrl,
                    Icons.person_rounded,
                  ),
                  const SizedBox(height: 14),

                  // ── Field 3: POC Contact ────────────────────────────────
                  _buildPopupTextField(
                    'Driver / POC Contact Number',
                    pocContactCtrl,
                    Icons.phone_rounded,
                    keyboardType: TextInputType.phone,
                  ),
                  const SizedBox(height: 14),

                  // ── Vehicle Type Grid ───────────────────────────────────
                  Text(
                    'Vehicle Type',
                    style: GoogleFonts.poppins(
                      color: Colors.white60,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 10),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.9,
                    ),
                    itemCount: kVehicleTypes.length,
                    itemBuilder: (_, i) {
                      final opt     = kVehicleTypes[i];
                      final isSelected = opt.value == selectedType;
                      return GestureDetector(
                        onTap: () => setModal(() => selectedType = opt.value),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? opt.color.withOpacity(0.18)
                                : bgColor,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isSelected
                                  ? opt.color
                                  : Colors.white.withOpacity(0.07),
                              width: isSelected ? 1.5 : 1,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                opt.icon,
                                color: isSelected ? opt.color : Colors.white38,
                                size: 26,
                              ),
                              const SizedBox(height: 5),
                              Text(
                                opt.label,
                                style: GoogleFonts.poppins(
                                  color: isSelected ? opt.color : Colors.white38,
                                  fontSize: 10,
                                  fontWeight: isSelected
                                      ? FontWeight.w600
                                      : FontWeight.normal,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(selectedOption.icon, color: selectedOption.color, size: 16),
                      const SizedBox(width: 6),
                      Text(
                        '${selectedOption.label} selected',
                        style: GoogleFonts.poppins(
                          color: selectedOption.color,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),

                  // ── Submit Button ───────────────────────────────────────
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accentBlue,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: isSubmitting
                          ? null
                          : () async {
                              final vNum = vehicleNumberCtrl.text.trim();
                              final poc  = pocNameCtrl.text.trim();

                              if (vNum.isEmpty || poc.isEmpty) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                        'Vehicle number and driver name are required.'),
                                  ),
                                );
                                return;
                              }

                              setModal(() => isSubmitting = true);

                              try {
                                final vehicle = VehicleModel(
                                  id: 'vehicle_${DateTime.now().millisecondsSinceEpoch}',
                                  // name kept as vehicle number for display
                                  name: vNum,
                                  type: selectedType,
                                  lat: 27.1767,
                                  lng: 78.0081,
                                  speed: 0,
                                  fuel: 100.0,
                                  heading: 0.0,
                                  status: 'idle',
                                  lastUpdate: DateTime.now(),
                                  vehicleReg: vNum,
                                  pocName: poc,
                                  pocContact: pocContactCtrl.text.trim(),
                                  location: 'Awaiting GPS…',
                                  isLive: false,
                                );

                                final success = await Provider.of<FleetProvider>(
                                        context,
                                        listen: false)
                                    .addVehicle(vehicle);

                                if (context.mounted) {
                                  Navigator.pop(context);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(success
                                          ? '✅ $vNum added to fleet'
                                          : '⚠️ Saved locally'),
                                      backgroundColor: success
                                          ? statusGreen
                                          : Colors.orange,
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                }
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Error: $e'),
                                      backgroundColor: Colors.red,
                                    ),
                                  );
                                }
                              } finally {
                                if (context.mounted) {
                                  setModal(() => isSubmitting = false);
                                }
                              }
                            },
                      child: isSubmitting
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.add, color: Colors.white),
                                const SizedBox(width: 8),
                                Text(
                                  'Add to Fleet',
                                  style: GoogleFonts.poppins(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ── Build ───────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgColor,
      body: Consumer<FleetProvider>(
        builder: (context, fleet, _) {
          return SafeArea(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeader(),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: _buildQuickStats(fleet),
                  ),
                  const SizedBox(height: 20),
                  _buildSectionHeader(
                    title: 'Live Analytics',
                    trailing: GestureDetector(
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const VehicleListScreen()),
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: accentBlue.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${fleet.totalVehicles}',
                              style: GoogleFonts.poppins(
                                  color: accentBlue,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'View All',
                              style: GoogleFonts.poppins(
                                  color: accentBlue,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  _buildLiveVehicleCarousel(fleet),
                  const SizedBox(height: 20),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: ElevatedButton.icon(
                        onPressed: _showAddVehicleSheet,
                        icon: const Icon(Icons.add, color: Colors.white),
                        label: Text(
                          'Add New Vehicle',
                          style: GoogleFonts.poppins(
                              fontWeight: FontWeight.w600, color: Colors.white),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accentBlue,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
                          elevation: 4,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 25),
                  _buildAnalyticsSummary(fleet),
                  const SizedBox(height: 40),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ── Widgets ─────────────────────────────────────────────────────────────────

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ProfileScreen())),
            icon: const Icon(Icons.person_outline, color: Colors.white70),
          ),
          Column(
            children: [
              Text(
                'FLEET MANAGER',
                style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold),
              ),
              Consumer<FleetProvider>(
                builder: (_, fleet, __) => Text(
                  '${fleet.liveVehicles} of ${fleet.totalVehicles} online',
                  style:
                      GoogleFonts.poppins(color: statusGreen, fontSize: 10),
                ),
              ),
            ],
          ),
          IconButton(
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const SettingsScreen())),
            icon: const Icon(Icons.settings_outlined, color: Colors.white70),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader({required String title, Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                width: 4,
                height: 20,
                decoration: BoxDecoration(
                  color: accentBlue,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                title,
                style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w600),
              ),
            ],
          ),
          if (trailing != null) trailing,
        ],
      ),
    );
  }

  Widget _buildQuickStats(FleetProvider fleet) {
    return Row(
      children: [
        Expanded(
            child: _buildStatCard(
                'Total', '${fleet.totalVehicles}', Icons.directions_car, accentBlue)),
        const SizedBox(width: 12),
        Expanded(
            child: _buildStatCard(
                'Live', '${fleet.liveVehicles}', Icons.circle, statusGreen)),
        const SizedBox(width: 12),
        Expanded(
            child: _buildStatCard(
                'Alerts',
                '${fleet.alertCount}',
                Icons.notifications_active,
                fleet.criticalAlertCount > 0 ? Colors.red : Colors.orange)),
      ],
    );
  }

  Widget _buildStatCard(
      String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withOpacity(0.2)),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 8),
          Text(value,
              style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold)),
          Text(label,
              style: GoogleFonts.poppins(color: Colors.white54, fontSize: 11)),
        ],
      ),
    );
  }

  Widget _buildLiveVehicleCarousel(FleetProvider fleet) {
    if (fleet.vehicles.isEmpty) {
      return SizedBox(
        height: 240,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.directions_car, color: Colors.white24, size: 48),
              const SizedBox(height: 10),
              Text('No vehicles added yet',
                  style: GoogleFonts.poppins(color: Colors.white24)),
              const SizedBox(height: 6),
              Text("Tap 'Add New Vehicle' to get started",
                  style:
                      GoogleFonts.poppins(color: Colors.white24, fontSize: 12)),
            ],
          ),
        ),
      );
    }

    return SizedBox(
      height: 250,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: fleet.vehicles.length,
        itemBuilder: (_, i) {
          final v       = fleet.vehicles[i];
          final vColor  = vehicleColor(v.type);
          final vIcon   = vehicleIcon(v.type);

          return GestureDetector(
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => LiveTrackingScreen(
                  selectedVehicleId: v.id,
                  vehicles: fleet.vehicles,
                ),
              ),
            ),
            child: Container(
              width: 270,
              margin: const EdgeInsets.only(right: 16),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: v.isLive
                      ? vColor.withOpacity(0.45)
                      : Colors.white10,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Top Row: icon + badge ──────────────────────────────
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Vehicle type icon in colored circle
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: vColor.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: vColor.withOpacity(0.3)),
                        ),
                        child: Icon(vIcon, color: vColor, size: 26),
                      ),
                      // Live badge
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: v.isLive
                              ? statusGreen.withOpacity(0.2)
                              : Colors.white.withOpacity(0.07),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.circle,
                              color: v.isLive ? statusGreen : Colors.white24,
                              size: 7,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              v.isLive ? 'LIVE' : 'OFFLINE',
                              style: TextStyle(
                                color:
                                    v.isLive ? statusGreen : Colors.white24,
                                fontWeight: FontWeight.bold,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  const Spacer(),

                  // ── Vehicle Number ─────────────────────────────────────
                  Text(
                    v.vehicleReg ?? 'Unknown',
                    style: GoogleFonts.poppins(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                    ),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),

                  // ── Driver name ────────────────────────────────────────
                  Row(
                    children: [
                      Icon(Icons.person_rounded,
                          color: vColor, size: 13),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          v.pocName ?? 'No Driver Assigned',
                          style: GoogleFonts.poppins(
                              color: vColor, fontSize: 12),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),

                  // ── Contact ────────────────────────────────────────────
                  if ((v.pocContact ?? '').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        children: [
                          const Icon(Icons.phone_rounded,
                              color: Colors.white30, size: 12),
                          const SizedBox(width: 4),
                          Text(
                            v.pocContact!,
                            style: GoogleFonts.poppins(
                                color: Colors.white30, fontSize: 11),
                          ),
                        ],
                      ),
                    ),

                  const SizedBox(height: 10),

                  // ── Speed + Location ───────────────────────────────────
                  Row(
                    children: [
                      Expanded(
                        child: _buildMetric(
                          'Speed',
                          v.isLive
                              ? '${v.speed.toStringAsFixed(0)} km/h'
                              : '0 km/h',
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildMetric(
                          'Loc',
                          v.isLive
                              ? (v.location ?? 'N/A')
                              : 'Offline',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildAnalyticsSummary(FleetProvider fleet) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Fleet Summary',
                style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w600),
              ),
              GestureDetector(
                onTap: _exportWeeklyReport,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                        colors: [gradientStart, gradientEnd]),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.download, color: Colors.white, size: 16),
                      const SizedBox(width: 6),
                      Text(
                        'EXPORT',
                        style: GoogleFonts.poppins(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 20),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [gradientStart, gradientEnd],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
                color: Colors.white.withOpacity(0.2), width: 1.5),
            boxShadow: [
              BoxShadow(
                color: gradientEnd.withOpacity(0.3),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.2),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.analytics,
                              color: Colors.white, size: 28),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              DateTime.now().toString().split(' ')[0],
                              style: GoogleFonts.poppins(
                                  color: Colors.white70, fontSize: 12),
                            ),
                            Text(
                              'TODAY',
                              style: GoogleFonts.poppins(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Text(
                      '${fleet.totalTrips} trips',
                      style: GoogleFonts.poppins(
                          color: Colors.white70, fontSize: 14),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${fleet.totalDistance.toStringAsFixed(1)} km',
                      style: GoogleFonts.poppins(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.1),
                  shape: BoxShape.circle,
                  border:
                      Border.all(color: Colors.white.withOpacity(0.2)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      fleet.avgSpeed.toStringAsFixed(1),
                      style: GoogleFonts.poppins(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'km/h',
                      style: GoogleFonts.poppins(
                          color: Colors.white70, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPopupTextField(
    String hint,
    TextEditingController controller,
    IconData icon, {
    TextInputType keyboardType = TextInputType.text,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        prefixIcon: Icon(icon, color: accentBlue, size: 20),
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white24),
        filled: true,
        fillColor: bgColor,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  Widget _buildMetric(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label,
            style: const TextStyle(color: Colors.white24, fontSize: 10)),
        Text(
          value,
          style: const TextStyle(
              color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}