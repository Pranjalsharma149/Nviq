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

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  // Colors & Theme
  final Color bgColor = const Color(0xff08080c);
  final Color cardColor = const Color(0xff12121e);
  final Color accentBlue = const Color(0xff3b82f6);
  final Color statusGreen = const Color(0xff10b981);
  final Color gradientStart = const Color(0xff1e3a8a);
  final Color gradientEnd = const Color(0xff3b82f6);

  @override
  void initState() {
    super.initState();
  }

  Future<void> _exportWeeklyReport() async {
    try {
      final fleet = Provider.of<FleetProvider>(context, listen: false);
      
      String csvContent = "NVIQ Fleet Tracking Report\n\n";
      csvContent += "Summary,Date,Trips,Distance(km),Avg Speed(km/h)\n";
      csvContent += "Today,${DateTime.now().toString().split(' ')[0]},${fleet.totalTrips},${fleet.totalDistance.toStringAsFixed(1)},${fleet.avgSpeed.toStringAsFixed(1)}\n\n";
      
      csvContent += "\nVehicle Status:\n";
      csvContent += "Vehicle Name,Registration,Status,Speed,Fuel,Location\n";
      
      for (var vehicle in fleet.vehicles) {
        csvContent += "${vehicle.name},${vehicle.vehicleReg ?? 'N/A'},${vehicle.status},${vehicle.speed.toStringAsFixed(0)} km/h,${vehicle.fuel.toStringAsFixed(0)}%,${vehicle.location ?? 'Unknown'}\n";
      }
      
      csvContent += "\nTotal Vehicles: ${fleet.totalVehicles}\n";
      csvContent += "Live Vehicles: ${fleet.liveVehicles}\n";
      csvContent += "Alerts: ${fleet.alertCount}\n";

      final directory = await getTemporaryDirectory();
      final path = "${directory.path}/NVIQ_Fleet_Report_${DateTime.now().millisecondsSinceEpoch}.csv";
      final file = File(path);
      await file.writeAsString(csvContent);

      await Share.shareXFiles([XFile(path)], text: 'NVIQ Fleet Report');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Export failed: $e")),
        );
      }
    }
  }

  void _showAddVehicleSheet() {
    final nameController = TextEditingController();
    final numberController = TextEditingController();
    final deviceIdController = TextEditingController(); // For GPS device ID
    String selectedType = 'Car';
    bool isSubmitting = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) {
          return Container(
            padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
                left: 20,
                right: 20,
                top: 20),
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
                  Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(10)))),
                  const SizedBox(height: 25),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: [gradientStart, gradientEnd]),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.add_circle, color: Colors.white, size: 28),
                      ),
                      const SizedBox(width: 16),
                      Text("Register Vehicle", style: GoogleFonts.poppins(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                    ],
                  ),
                  const SizedBox(height: 24),
                  
                  _buildPopupTextField("Vehicle Name", nameController, Icons.directions_car),
                  const SizedBox(height: 15),
                  _buildPopupTextField("Vehicle Number", numberController, Icons.pin),
                  const SizedBox(height: 15),
                  _buildPopupTextField("GPS Device ID / IMEI", deviceIdController, Icons.gps_fixed),
                  const SizedBox(height: 15),
                  
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: bgColor,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: selectedType,
                        isExpanded: true,
                        dropdownColor: cardColor,
                        style: const TextStyle(color: Colors.white),
                        items: ['Car', 'Truck', 'Bike', 'Auto'].map((type) {
                          return DropdownMenuItem(
                            value: type,
                            child: Row(
                              children: [
                                Icon(
                                  type == 'Bike' ? Icons.two_wheeler : 
                                  type == 'Truck' ? Icons.local_shipping : 
                                  type == 'Auto' ? Icons.electric_rickshaw : 
                                  Icons.directions_car,
                                  color: accentBlue,
                                  size: 20,
                                ),
                                const SizedBox(width: 12),
                                Text(type, style: GoogleFonts.poppins(color: Colors.white)),
                              ],
                            ),
                          );
                        }).toList(),
                        onChanged: (value) {
                          setModalState(() => selectedType = value!);
                        },
                      ),
                    ),
                  ),
                  
                  const SizedBox(height: 10),
                  Text(
                    "💡 Enter the IMEI/Device ID from your 2G GPS tracker",
                    style: GoogleFonts.poppins(color: Colors.white38, fontSize: 11),
                  ),
                  
                  const SizedBox(height: 25),
            
                  SizedBox(
                    width: double.infinity,
                    height: 55,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accentBlue,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      onPressed: isSubmitting ? null : () async {
                        if (nameController.text.isNotEmpty && numberController.text.isNotEmpty) {
                          setModalState(() => isSubmitting = true);
                          
                          try {
                            final vehicle = VehicleModel(
                              id: deviceIdController.text.isNotEmpty 
                                  ? deviceIdController.text.trim()
                                  : 'vehicle_${DateTime.now().millisecondsSinceEpoch}',
                              name: nameController.text,
                              type: selectedType.toLowerCase(),
                              lat: 27.1767,
                              lng: 78.0081,
                              speed: 0,
                              fuel: 100.0,
                              heading: 0.0,
                              status: 'idle',
                              lastUpdate: DateTime.now(),
                              vehicleReg: numberController.text,
                              location: "Awaiting GPS...",
                              isLive: false,
                            );
                            
                            final success = await Provider.of<FleetProvider>(context, listen: false)
                                .addVehicle(vehicle);
                            
                            if (context.mounted) {
                              Navigator.pop(context);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(success ? "✅ ${nameController.text} added to fleet" : "⚠️ Local save successful"),
                                  backgroundColor: success ? statusGreen : Colors.orange,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text("Error: $e"), backgroundColor: Colors.red),
                              );
                            }
                          } finally {
                            if (context.mounted) setModalState(() => isSubmitting = false);
                          }
                        }
                      },
                      child: isSubmitting 
                        ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.add, color: Colors.white),
                              const SizedBox(width: 8),
                              Text("Add to Fleet", style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold)),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgColor,
      body: Consumer<FleetProvider>(
        builder: (context, fleet, child) {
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
                  Padding(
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
                            Text("Live Analytics", style: GoogleFonts.poppins(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600)),
                          ],
                        ),
                        GestureDetector(
                          onTap: () => Navigator.push(
                            context, 
                            MaterialPageRoute(builder: (context) => const VehicleListScreen())
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(color: accentBlue.withOpacity(0.1), borderRadius: BorderRadius.circular(20)),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text("${fleet.totalVehicles}", style: GoogleFonts.poppins(color: accentBlue, fontSize: 12, fontWeight: FontWeight.bold)),
                                const SizedBox(width: 4),
                                Text("View All", style: GoogleFonts.poppins(color: accentBlue, fontSize: 12, fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                        )
                      ],
                    ),
                  ),
                  _buildLiveVehicleCarousel(fleet),
                  const SizedBox(height: 20),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: SizedBox(
                      width: double.infinity,
                      height: 55,
                      child: ElevatedButton.icon(
                        onPressed: _showAddVehicleSheet,
                        icon: const Icon(Icons.add, color: Colors.white),
                        label: Text("Add New Vehicle", style: GoogleFonts.poppins(fontWeight: FontWeight.w600, color: Colors.white)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accentBlue,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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

  Widget _buildQuickStats(FleetProvider fleet) {
    return Row(
      children: [
        Expanded(child: _buildStatCard("Total", "${fleet.totalVehicles}", Icons.directions_car, accentBlue)),
        const SizedBox(width: 12),
        Expanded(child: _buildStatCard("Live", "${fleet.liveVehicles}", Icons.circle, statusGreen)),
        const SizedBox(width: 12),
        Expanded(child: _buildStatCard("Alerts", "${fleet.alertCount}", Icons.notifications_active, fleet.criticalAlertCount > 0 ? Colors.red : Colors.orange)),
      ],
    );
  }

  Widget _buildStatCard(String label, String value, IconData icon, Color color) {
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
          Text(value, style: GoogleFonts.poppins(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
          Text(label, style: GoogleFonts.poppins(color: Colors.white54, fontSize: 11)),
        ],
      ),
    );
  }

  Widget _buildLiveVehicleCarousel(FleetProvider fleet) {
    if (fleet.vehicles.isEmpty) {
      return SizedBox(
        height: 230,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.directions_car, color: Colors.white24, size: 48),
              const SizedBox(height: 10),
              Text("No vehicles added yet", style: GoogleFonts.poppins(color: Colors.white24)),
              const SizedBox(height: 8),
              Text("Tap 'Add New Vehicle' to get started", style: GoogleFonts.poppins(color: Colors.white24, fontSize: 12)),
            ],
          ),
        ),
      );
    }
    
    return SizedBox(
      height: 230,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: fleet.vehicles.length,
        itemBuilder: (context, index) {
          final vehicle = fleet.vehicles[index];
          return GestureDetector(
            onTap: () => Navigator.push(
              context, 
              MaterialPageRoute(
                builder: (context) => LiveTrackingScreen(
                  selectedVehicleId: vehicle.id,
                  vehicles: fleet.vehicles,
                )
              )
            ),
            child: Container(
              width: 280, // Reduced from 310 to prevent overflow
              margin: const EdgeInsets.only(right: 16),
              padding: const EdgeInsets.all(20), // Reduced from 24
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(24), // Reduced from 30
                border: Border.all(color: vehicle.isLive ? accentBlue.withOpacity(0.4) : Colors.white10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Icon(vehicle.vehicleIcon, color: vehicle.isLive ? accentBlue : Colors.white24, size: 28),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: vehicle.isLive ? statusGreen.withOpacity(0.2) : Colors.white.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.circle, color: vehicle.isLive ? statusGreen : Colors.white24, size: 8),
                            const SizedBox(width: 4),
                            Text(vehicle.isLive ? "LIVE" : "OFFLINE", 
                              style: TextStyle(color: vehicle.isLive ? statusGreen : Colors.white24, fontWeight: FontWeight.bold, fontSize: 10)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  // Fixed: Wrapped in Flexible to prevent overflow
                  Flexible(
                    child: Text(
                      vehicle.name, 
                      style: GoogleFonts.poppins(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                  ),
                  Text(
                    vehicle.vehicleReg ?? "No Reg", 
                    style: GoogleFonts.poppins(color: accentBlue, fontSize: 12),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _buildMetric("Speed", vehicle.isLive ? "${vehicle.speed.toStringAsFixed(0)} km/h" : "0 km/h"),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildMetric("Loc", vehicle.isLive ? (vehicle.location ?? "N/A") : "Offline"),
                      ),
                    ],
                  )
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
              Text("Fleet Summary", style: GoogleFonts.poppins(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600)),
              GestureDetector(
                onTap: _exportWeeklyReport,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [gradientStart, gradientEnd]),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.download, color: Colors.white, size: 16),
                      const SizedBox(width: 6),
                      Text("EXPORT", style: GoogleFonts.poppins(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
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
            gradient: LinearGradient(colors: [gradientStart, gradientEnd], begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withOpacity(0.2), width: 1.5),
            boxShadow: [
              BoxShadow(
                color: gradientEnd.withOpacity(0.3),
                blurRadius: 20,
                offset: const Offset(0, 8),
              )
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
                          child: const Icon(Icons.analytics, color: Colors.white, size: 28),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(DateTime.now().toString().split(' ')[0], style: GoogleFonts.poppins(color: Colors.white70, fontSize: 12)),
                            Text("TODAY", style: GoogleFonts.poppins(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Text("${fleet.totalTrips} trips", style: GoogleFonts.poppins(color: Colors.white70, fontSize: 14)),
                    const SizedBox(height: 4),
                    Text("${fleet.totalDistance.toStringAsFixed(1)} km", style: GoogleFonts.poppins(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.1),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white.withOpacity(0.2)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(fleet.avgSpeed.toStringAsFixed(1), style: GoogleFonts.poppins(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                    Text("km/h", style: GoogleFonts.poppins(color: Colors.white70, fontSize: 11)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPopupTextField(String hint, TextEditingController controller, IconData icon) {
    return TextField(
      controller: controller,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        prefixIcon: Icon(icon, color: accentBlue, size: 20),
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white24),
        filled: true,
        fillColor: bgColor,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      ),
    );
  }

  Widget _buildMetric(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: const TextStyle(color: Colors.white24, fontSize: 10)),
        Text(
          value, 
          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold), 
          maxLines: 1, 
          overflow: TextOverflow.ellipsis
        ),
      ],
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (context) => const ProfileScreen())),
            icon: const Icon(Icons.person_outline, color: Colors.white70),
          ),
          Column(
            children: [
              Text("FLEET MANAGER", style: GoogleFonts.poppins(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
              Consumer<FleetProvider>(
                builder: (context, fleet, _) {
                  return Text(
                    "${fleet.liveVehicles} of ${fleet.totalVehicles} online",
                    style: GoogleFonts.poppins(color: statusGreen, fontSize: 10),
                  );
                },
              ),
            ],
          ),
          IconButton(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (context) => const SettingsScreen())),
            icon: const Icon(Icons.settings_outlined, color: Colors.white70),
          ),
        ],
      ),
    );
  }
}
