import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../providers/fleet_provider.dart';
import '../models/vehicle_model.dart';
import 'live_tracking_screen.dart';

class VehicleListScreen extends StatefulWidget {
  const VehicleListScreen({super.key});

  @override
  State<VehicleListScreen> createState() => _VehicleListScreenState();
}

class _VehicleListScreenState extends State<VehicleListScreen> {
  final Color bgColor = const Color(0xff08080c);
  final Color cardColor = const Color(0xff12121e);
  final Color accentBlue = const Color(0xff3b82f6);
  final Color statusGreen = const Color(0xff10b981);

  String searchQuery = "";

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: Colors.white, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          children: [
            Text("Registered Fleet", style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
            Consumer<FleetProvider>(
              builder: (context, fleet, _) {
                return Text(
                  "${fleet.totalVehicles} vehicles",
                  style: GoogleFonts.poppins(color: Colors.white54, fontSize: 11),
                );
              },
            ),
          ],
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.white70),
            onPressed: () async {
              final fleet = Provider.of<FleetProvider>(context, listen: false);
              await fleet.refreshVehicles();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text("✅ Fleet refreshed"), backgroundColor: Colors.green),
                );
              }
            },
          ),
        ],
      ),
      body: Consumer<FleetProvider>(
        builder: (context, fleet, child) {
          final filteredVehicles = fleet.vehicles.where((v) {
            return v.name.toLowerCase().contains(searchQuery.toLowerCase()) ||
                   (v.vehicleReg?.toLowerCase() ?? '').contains(searchQuery.toLowerCase());
          }).toList();

          return Column(
            children: [
              // Search Bar
              Padding(
                padding: const EdgeInsets.all(20),
                child: TextField(
                  onChanged: (value) => setState(() => searchQuery = value),
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    hintText: "Search by name or plate...",
                    hintStyle: const TextStyle(color: Colors.white24),
                    prefixIcon: Icon(Icons.search, color: accentBlue),
                    filled: true,
                    fillColor: cardColor,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(15)),
                  ),
                ),
              ),

              // Stats Row
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    _buildMiniStat("Total", "${fleet.totalVehicles}", Colors.white60),
                    const SizedBox(width: 16),
                    _buildMiniStat("Live", "${fleet.liveVehicles}", statusGreen),
                    const SizedBox(width: 16),
                    _buildMiniStat("Moving", "${fleet.movingVehicles}", accentBlue),
                    const SizedBox(width: 16),
                    _buildMiniStat("Idle", "${fleet.idleVehicles}", Colors.orange),
                  ],
                ),
              ),

              const SizedBox(height: 15),

              // Vehicle List
              Expanded(
                child: filteredVehicles.isEmpty
                    ? _buildEmptyState()
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        itemCount: filteredVehicles.length,
                        itemBuilder: (context, index) {
                          final vehicle = filteredVehicles[index];
                          return _buildVehicleCard(vehicle, fleet);
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildMiniStat(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Text(value, style: GoogleFonts.poppins(color: color, fontSize: 16, fontWeight: FontWeight.bold)),
            Text(label, style: GoogleFonts.poppins(color: Colors.white38, fontSize: 9)),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.directions_car, color: Colors.white10, size: 80),
          const SizedBox(height: 16),
          Text("No vehicles found", style: GoogleFonts.poppins(color: Colors.white24, fontSize: 16)),
          const SizedBox(height: 8),
          Text("Add vehicles from the Dashboard", style: GoogleFonts.poppins(color: Colors.white12, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _buildVehicleCard(VehicleModel vehicle, FleetProvider fleet) {
    return Container(
      margin: const EdgeInsets.only(bottom: 15),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: vehicle.isLive ? accentBlue.withOpacity(0.4) : Colors.white.withOpacity(0.05),
          width: vehicle.isLive ? 1.5 : 1,
        ),
        boxShadow: vehicle.isLive
            ? [BoxShadow(color: accentBlue.withOpacity(0.15), blurRadius: 12, offset: const Offset(0, 4))]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () {
            // ✅ NAVIGATE TO LIVE TRACKING WITH SELECTED VEHICLE
            fleet.selectVehicle(vehicle.id);
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => LiveTrackingScreen(
                  selectedVehicleId: vehicle.id,
                  vehicles: fleet.vehicles,
                ),
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                // Vehicle Icon with Status Indicator
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: bgColor,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: vehicle.isLive ? statusGreen.withOpacity(0.3) : Colors.white10,
                    ),
                  ),
                  child: Stack(
                    children: [
                      Icon(
                        vehicle.vehicleIcon,
                        color: vehicle.isLive ? accentBlue : Colors.white24,
                        size: 24,
                      ),
                      if (vehicle.isLive)
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: statusGreen,
                              shape: BoxShape.circle,
                              border: Border.all(color: cardColor, width: 1.5),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),

                // Vehicle Info
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              vehicle.name,
                              style: GoogleFonts.poppins(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontSize: 15,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (vehicle.isLive)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: statusGreen.withOpacity(0.15),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                "LIVE",
                                style: GoogleFonts.poppins(color: statusGreen, fontSize: 9, fontWeight: FontWeight.bold),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(Icons.pin, color: accentBlue.withOpacity(0.6), size: 12),
                          const SizedBox(width: 4),
                          Text(
                            vehicle.vehicleReg ?? 'No Reg',
                            style: GoogleFonts.poppins(color: accentBlue.withOpacity(0.8), fontSize: 12),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(Icons.speed, color: Colors.white30, size: 12),
                          const SizedBox(width: 4),
                          Text(
                            "${vehicle.speed.toStringAsFixed(0)} km/h",
                            style: const TextStyle(color: Colors.white54, fontSize: 11),
                          ),
                          const SizedBox(width: 12),
                          Icon(Icons.local_gas_station, color: Colors.white30, size: 12),
                          const SizedBox(width: 4),
                          Text(
                            "${vehicle.fuel.toStringAsFixed(0)}%",
                            style: const TextStyle(color: Colors.white54, fontSize: 11),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Actions
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Track Button
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: accentBlue.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(Icons.location_on, color: accentBlue, size: 20),
                    ),
                    const SizedBox(width: 8),
                    // Edit Button
                    IconButton(
                      icon: Icon(Icons.edit, color: Colors.white54, size: 18),
                      onPressed: () => _editVehicle(vehicle, fleet),
                    ),
                    // Delete Button
                    IconButton(
                      icon: Icon(Icons.delete_outline, color: Colors.red.withOpacity(0.7), size: 18),
                      onPressed: () => _deleteVehicle(vehicle, fleet),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ).animate().fadeIn(duration: 300.ms).slideX(begin: 0.1, end: 0);
  }

  void _editVehicle(VehicleModel vehicle, FleetProvider fleet) {
    final nameController = TextEditingController(text: vehicle.name);
    final numberController = TextEditingController(text: vehicle.vehicleReg);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom + 20,
          left: 20,
          right: 20,
          top: 20,
        ),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(10)))),
            const SizedBox(height: 25),
            Text("Edit Vehicle Details", style: GoogleFonts.poppins(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 20),
            _buildTextField("Vehicle Name", nameController, Icons.edit),
            const SizedBox(height: 15),
            _buildTextField("Vehicle Number", numberController, Icons.pin),
            const SizedBox(height: 25),
            SizedBox(
              width: double.infinity,
              height: 55,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: accentBlue),
                onPressed: () {
                  if (nameController.text.isNotEmpty && numberController.text.isNotEmpty) {
                    final updatedVehicle = vehicle.copyWith(
                      name: nameController.text,
                      vehicleReg: numberController.text,
                    );
                    fleet.updateVehicle(vehicle.id, updatedVehicle);
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text("Vehicle updated"), backgroundColor: statusGreen, behavior: SnackBarBehavior.floating),
                    );
                  }
                },
                child: Text("Update Vehicle", style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _deleteVehicle(VehicleModel vehicle, FleetProvider fleet) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: cardColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.warning_amber, color: Colors.orange, size: 28),
            const SizedBox(width: 12),
            Text("Delete Vehicle?", style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.w600)),
          ],
        ),
        content: Text(
          "This will permanently remove \"${vehicle.name}\" from your fleet.",
          style: GoogleFonts.poppins(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text("Cancel", style: GoogleFonts.poppins(color: accentBlue)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red.withOpacity(0.8)),
            onPressed: () {
              fleet.removeVehicle(vehicle.id);
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text("${vehicle.name} removed"),
                  backgroundColor: Colors.red,
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
            child: Text("Delete", style: GoogleFonts.poppins(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildTextField(String hint, TextEditingController controller, IconData icon) {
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
}