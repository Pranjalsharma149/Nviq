import 'dart:async';
import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:provider/provider.dart';

import '../models/vehicle_model.dart';
import '../providers/fleet_provider.dart';
import '../services/socket_service.dart'; // Import Socket Service
import 'alerts_screen.dart';

class LiveTrackingScreen extends StatefulWidget {
  final String? selectedVehicleId;
  final List<VehicleModel> vehicles;

  const LiveTrackingScreen({super.key, this.selectedVehicleId, this.vehicles = const []});

  @override
  State<LiveTrackingScreen> createState() => _LiveTrackingScreenState();
}

class _LiveTrackingScreenState extends State<LiveTrackingScreen> with TickerProviderStateMixin {
  final Completer<GoogleMapController> _controller = Completer();

  String? activeId;
  late List<VehicleModel> _vehicles;

  final Map<String, LatLng> _currentPos = {};
  final Map<String, double> _currentRot = {};
  final Map<String, BitmapDescriptor> vehicleIcons = {};

  GoogleMapController? _mapController;

  @override
  void initState() {
    super.initState();
    activeId = widget.selectedVehicleId;
    _vehicles = widget.vehicles;

    _loadFallbackIcons();
    _initRealTimeData();
  }

  /// 🔌 BACKEND INTEGRATION: Connect Socket to UI
  void _initRealTimeData() {
    final socketService = SocketService();
    
    // Listen for real-time updates from your Node.js backend
    socketService.socket.on('vehicleMovement', (data) {
      if (!mounted) return;

      final String id = data['vehicleId'];
      final double lat = data['lat'];
      final double lng = data['lng'];
      final double heading = data['heading'] ?? 0.0;

      setState(() {
        _currentPos[id] = LatLng(lat, lng);
        _currentRot[id] = heading.toDouble();
        
        // If the updated vehicle is the one we are watching, move camera smoothly
        if (id == activeId && _mapController != null) {
          _mapController!.animateCamera(
            CameraUpdate.newLatLng(LatLng(lat, lng)),
          );
        }
      });
    });

    // Initial load from Provider
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final fleet = Provider.of<FleetProvider>(context, listen: false);
      if (_vehicles.isEmpty && fleet.vehicles.isNotEmpty) {
        setState(() {
          _vehicles = fleet.vehicles;
          activeId ??= _vehicles.first.id;
        });
      }
    });
  }

  @override
  void dispose() {
    // We don't close the socket here because other screens need it
    super.dispose();
  }

  Future<void> _loadFallbackIcons() async {
    vehicleIcons['truck'] = await _createIconCircle(Colors.orange, '🚚');
    vehicleIcons['car'] = await _createIconCircle(Colors.blue, '🚗');
    vehicleIcons['bike'] = await _createIconCircle(Colors.green, '🏍️');
    vehicleIcons['auto'] = await _createIconCircle(Colors.purple, '🛺');
    if (mounted) setState(() {});
  }

  Future<BitmapDescriptor> _createIconCircle(Color color, String emoji) async {
    const size = 120; // Slightly larger for production clarity
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    final paint = Paint()
      ..shader = ui.Gradient.radial(
        const Offset(size * 0.5, size * 0.5),
        size * 0.5,
        [color, color.withOpacity(0.2)],
      );

    canvas.drawCircle(const Offset(size * 0.5, size * 0.5), size * 0.4, paint);
    
    // Draw white border for "pop" on dark maps
    final borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4;
    canvas.drawCircle(const Offset(size * 0.5, size * 0.5), size * 0.4, borderPaint);

    final picture = recorder.endRecording();
    final image = await picture.toImage(size, size);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);

    return BitmapDescriptor.fromBytes(bytes!.buffer.asUint8List());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      body: _vehicles.isEmpty ? _buildEmptyState() : _buildMainUI(),
    );
  }

  Widget _buildMainUI() {
    final activeVehicle = _vehicles.firstWhere(
      (v) => v.id == activeId,
      orElse: () => _vehicles.first,
    );

    return Stack(
      children: [
        // 🗺️ THE MAP
        GoogleMap(
          initialCameraPosition: CameraPosition(
            target: LatLng(activeVehicle.lat, activeVehicle.lng),
            zoom: 15,
          ),
          onMapCreated: (controller) {
            _controller.complete(controller);
            _mapController = controller;
            _setMapStyle(controller);
          },
          markers: _buildVehicleMarkers(),
          myLocationEnabled: false,
          zoomControlsEnabled: false,
          mapToolbarEnabled: false,
          compassEnabled: false,
        ),

        // 🌃 GLASSMORPHIC TOP OVERLAY
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Container(
            padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 10, bottom: 20, left: 20, right: 20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [const Color(0xFF0F172A).withOpacity(0.8), Colors.transparent],
              ),
            ),
            child: Row(
              children: [
                _buildHeaderIcon(Icons.arrow_back_ios_new, () => Navigator.pop(context)),
                const SizedBox(width: 15),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("nVIQ Live Tracking", style: GoogleFonts.poppins(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
                      Text("${_vehicles.length} Active Vehicles", style: TextStyle(color: Colors.blueAccent, fontSize: 12, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
                _buildHeaderIcon(Icons.notifications_active, () {
                  Navigator.push(context, MaterialPageRoute(builder: (context) => const AlertsScreen()));
                }, badge: Provider.of<FleetProvider>(context).alertCount),
              ],
            ),
          ),
        ),

        // 🏎️ FLOATING VEHICLE CARD
        Positioned(
          bottom: 30,
          left: 15,
          right: 15,
          child: _buildProductionVehicleCard(activeVehicle),
        ),

        // 📏 QUICK STATS (Left Side)
        Positioned(
          left: 15,
          bottom: 180,
          child: _buildQuickStatsOverlay(),
        ),

        // 🏢 SELECTOR (Right Side)
        Positioned(
          right: 15,
          top: 150,
          child: _buildVehicleListSidebar(),
        ),
      ],
    );
  }

  // --- UI COMPONENTS ---

  Widget _buildHeaderIcon(IconData icon, VoidCallback onTap, {int badge = 0}) {
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white.withOpacity(0.1), borderRadius: BorderRadius.circular(15), border: Border.all(color: Colors.white12)),
            child: Icon(icon, color: Colors.white, size: 20),
          ),
          if (badge > 0)
            Positioned(
              right: -5,
              top: -5,
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                child: Text('$badge', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildProductionVehicleCard(VehicleModel vehicle) {
    return ClipRRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B).withOpacity(0.8),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: Colors.white10),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  CircleAvatar(radius: 25, backgroundColor: Colors.blueAccent.withOpacity(0.2), child: Icon(vehicle.statusIcon, color: Colors.blueAccent)),
                  const SizedBox(width: 15),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(vehicle.name, style: GoogleFonts.poppins(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                      Text(vehicle.location ?? "Moving through Highway", style: TextStyle(color: Colors.white70, fontSize: 12)),
                    ]),
                  ),
                  _buildSpeedGauge(vehicle.speed),
                ],
              ),
              const Divider(color: Colors.white10, height: 25),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _buildCardStat(Icons.local_gas_station, "${vehicle.fuel}%", "Fuel"),
                  _buildCardStat(Icons.timer, "2h 15m", "Drive Time"),
                  _buildCardStat(Icons.battery_charging_full, "${vehicle.batteryLevel ?? 85}%", "Battery"),
                ],
              )
            ],
          ),
        ),
      ),
    ).animate().slideY(begin: 1, end: 0, duration: 600.ms, curve: Curves.easeOutCubic);
  }

  Widget _buildSpeedGauge(double speed) {
    return Column(
      children: [
        Text("${speed.toInt()}", style: GoogleFonts.orbitron(color: Colors.greenAccent, fontSize: 24, fontWeight: FontWeight.bold)),
        const Text("km/h", style: TextStyle(color: Colors.white38, fontSize: 10)),
      ],
    );
  }

  Widget _buildCardStat(IconData icon, String val, String label) {
    return Row(children: [
      Icon(icon, color: Colors.blueAccent, size: 16),
      const SizedBox(width: 8),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(val, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
        Text(label, style: const TextStyle(color: Colors.white38, fontSize: 10)),
      ]),
    ]);
  }

  Widget _buildVehicleListSidebar() {
    return Container(
      width: 55,
      decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white10)),
      child: ListView.builder(
        shrinkWrap: true,
        itemCount: _vehicles.length,
        itemBuilder: (context, i) {
          final isSelected = _vehicles[i].id == activeId;
          return GestureDetector(
            onTap: () => setState(() => activeId = _vehicles[i].id),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: AnimatedContainer(
                duration: 300.ms,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: isSelected ? Colors.blueAccent : Colors.transparent, shape: BoxShape.circle),
                child: Icon(Icons.local_shipping, color: Colors.white, size: 20),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildQuickStatsOverlay() {
    return Consumer<FleetProvider>(builder: (context, fleet, _) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(15), border: Border.all(color: Colors.white10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _quickStatItem("ON ROAD", "${fleet.movingVehicles}", Colors.greenAccent),
          const SizedBox(height: 5),
          _quickStatItem("IDLE", "${fleet.idleVehicles}", Colors.orangeAccent),
        ]),
      );
    });
  }

  Widget _quickStatItem(String label, String val, Color color) {
    return Row(children: [
      Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      const SizedBox(width: 8),
      Text("$label: ", style: const TextStyle(color: Colors.white54, fontSize: 10)),
      Text(val, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 10)),
    ]);
  }

  Set<Marker> _buildVehicleMarkers() {
    return _vehicles.map((v) {
      return Marker(
        markerId: MarkerId(v.id),
        position: _currentPos[v.id] ?? LatLng(v.lat, v.lng),
        rotation: _currentRot[v.id] ?? v.heading,
        icon: vehicleIcons[v.type] ?? BitmapDescriptor.defaultMarker,
        anchor: const Offset(0.5, 0.5),
        onTap: () => setState(() => activeId = v.id),
      );
    }).toSet();
  }

  void _setMapStyle(GoogleMapController controller) {
    // Optional: Add your custom SnazzyMaps JSON string here for a dark mode look
  }

  Widget _buildEmptyState() {
    return const Center(child: CircularProgressIndicator(color: Colors.blueAccent));
  }
}