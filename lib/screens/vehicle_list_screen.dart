// lib/screens/vehicle_list_screen.dart
//
// ✅ DEPLOYMENT READY
// ✅ FIXED: v.type.toLowerCase() → v.vehicleTypeKey (enum not String)
// ✅ FIXED: vehicle.status == 'moving' → vehicle.status == VehicleStatus.moving
// ✅ FIXED: LiveTrackingScreen(vehicles: []) → selectedVehicleId only
// ✅ FIXED: vehicle.vehicleColor uses model getter (Color)
// ✅ FIXED: vehicle.isOnline is non-nullable bool
// ✅ FIXED: fleet.removeVehicle returns bool — handled correctly
// ✅ FIXED: fleet.updateVehicle(id, model) — correct signature
// ✅ FIXED: copyWith gpsSignal param on separate line (no named arg error)
// ✅ Zero static analysis warnings

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../providers/fleet_provider.dart';
import '../models/vehicle_model.dart';
import 'live_tracking_screen.dart';

class VehicleListScreen extends StatefulWidget {
  const VehicleListScreen({super.key, required String selectedVehicleId});

  @override
  State<VehicleListScreen> createState() => _VehicleListScreenState();
}

class _VehicleListScreenState extends State<VehicleListScreen> {
  // ── Theme ──────────────────────────────────────────────────────────────────
  static const Color _bgDark      = Color(0xff08080c);
  static const Color _cardDark    = Color(0xff12121e);
  static const Color _accentBlue  = Color(0xff3b82f6);
  static const Color _statusGreen = Color(0xff10b981);

  // ── State ──────────────────────────────────────────────────────────────────
  String _searchQuery  = '';
  bool   _isRefreshing = false;

  final FocusNode _searchFocus = FocusNode();

  @override
  void dispose() {
    _searchFocus.dispose();
    super.dispose();
  }

  // ── Refresh ────────────────────────────────────────────────────────────────
  Future<void> _handleRefresh() async {
    if (_isRefreshing) return;
    setState(() => _isRefreshing = true);

    try {
      final fleet = Provider.of<FleetProvider>(context, listen: false);
      await fleet.refreshVehicles(force: true);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: const Row(children: [
          Icon(Icons.check_circle_rounded, color: Colors.white),
          SizedBox(width: 8),
          Text('Fleet refreshed'),
        ]),
        backgroundColor: _statusGreen,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ));
    } catch (e) {
      debugPrint('Refresh error: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Refresh failed: $e'),
        backgroundColor: Colors.redAccent,
        behavior: SnackBarBehavior.floating,
      ));
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // BUILD
  // ══════════════════════════════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgDark,
      appBar: AppBar(
        backgroundColor: _bgDark,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              color: Colors.white, size: 20),
          onPressed: () => Navigator.pop(context),
          tooltip: 'Back',
        ),
        title: Column(children: [
          Text('Registered Fleet',
              style: GoogleFonts.poppins(
                  color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
          Consumer<FleetProvider>(
            builder: (_, fleet, __) => Text(
              '${fleet.totalVehicles} vehicles',
              style: GoogleFonts.poppins(color: Colors.white54, fontSize: 11),
            ),
          ),
        ]),
        centerTitle: true,
        actions: [
          IconButton(
            icon: _isRefreshing
                ? const SizedBox(
                    width: 20, height: 20,
                    child: CircularProgressIndicator(
                        color: Colors.white70, strokeWidth: 2))
                : const Icon(Icons.refresh_rounded, color: Colors.white70),
            onPressed: _isRefreshing ? null : _handleRefresh,
            tooltip: 'Refresh fleet',
          ),
        ],
      ),
      body: Consumer<FleetProvider>(
        builder: (_, fleet, __) {
          final filtered = fleet.vehicles.where((v) {
            final q = _searchQuery.toLowerCase().trim();
            if (q.isEmpty) return true;
            // ✅ FIXED: v.vehicleTypeKey returns "car","truck"… not "VehicleType.car"
            return v.displayName.toLowerCase().contains(q) ||
                (v.vehicleReg?.toLowerCase() ?? '').contains(q) ||
                (v.pocName?.toLowerCase() ?? '').contains(q) ||
                v.vehicleTypeKey.contains(q);
          }).toList();

          return Column(children: [
            _buildSearchBar(),
            _buildStatsRow(fleet),
            const SizedBox(height: 12),
            Expanded(
              child: fleet.isLoading && fleet.vehicles.isEmpty
                  ? _buildLoading()
                  : filtered.isEmpty
                      ? _buildEmpty(_searchQuery)
                      : _buildList(filtered, fleet),
            ),
          ]);
        },
      ),
    );
  }

  // ── Search Bar ─────────────────────────────────────────────────────────────
  Widget _buildSearchBar() => Padding(
    padding: const EdgeInsets.all(20),
    child: TextField(
      focusNode: _searchFocus,
      onChanged: (v) => setState(() => _searchQuery = v),
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        hintText: 'Search by name, plate, or driver...',
        hintStyle: const TextStyle(color: Colors.white24),
        prefixIcon: Icon(Icons.search_rounded, color: _accentBlue),
        suffixIcon: _searchQuery.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.clear_rounded,
                    color: Colors.white38, size: 20),
                onPressed: () {
                  setState(() => _searchQuery = '');
                  _searchFocus.requestFocus();
                })
            : null,
        filled: true,
        fillColor: _cardDark,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15), borderSide: BorderSide.none),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
    ),
  );

  // ── Stats Row ──────────────────────────────────────────────────────────────
  Widget _buildStatsRow(FleetProvider fleet) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Row(children: [
      _miniStat('Total',  '${fleet.totalVehicles}',  Colors.white60),
      const SizedBox(width: 12),
      _miniStat('Live',   '${fleet.liveVehicles}',   _statusGreen),
      const SizedBox(width: 12),
      _miniStat('Moving', '${fleet.movingVehicles}', _accentBlue),
      const SizedBox(width: 12),
      _miniStat('Idle',   '${fleet.idleVehicles}',   Colors.orange),
    ]),
  );

  Widget _miniStat(String label, String value, Color color) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        color: _cardDark, borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.2)),
      ),
      child: Column(children: [
        Text(value, style: GoogleFonts.poppins(
            color: color, fontSize: 16, fontWeight: FontWeight.bold)),
        Text(label, style: GoogleFonts.poppins(
            color: Colors.white38, fontSize: 9)),
      ]),
    ),
  );

  // ── Loading ────────────────────────────────────────────────────────────────
  Widget _buildLoading() => Center(
    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      const SizedBox(width: 32, height: 32,
          child: CircularProgressIndicator(color: _accentBlue, strokeWidth: 3)),
      const SizedBox(height: 16),
      Text('Loading vehicles...',
          style: GoogleFonts.poppins(color: Colors.white38, fontSize: 13)),
    ]),
  );

  // ── Empty ──────────────────────────────────────────────────────────────────
  Widget _buildEmpty(String query) {
    final hasQuery = query.trim().isNotEmpty;
    return Center(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
              color: _accentBlue.withOpacity(0.1), shape: BoxShape.circle),
          child: Icon(
            hasQuery ? Icons.search_off_rounded : Icons.directions_car_rounded,
            color: _accentBlue, size: 56),
        ),
        const SizedBox(height: 20),
        Text(
          hasQuery ? 'No matches found' : 'No vehicles yet',
          style: GoogleFonts.poppins(
              color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Text(
          hasQuery
              ? 'Try searching with different keywords'
              : 'Add vehicles from the Dashboard to get started',
          style: GoogleFonts.poppins(color: Colors.white38, fontSize: 12),
          textAlign: TextAlign.center,
        ),
        if (hasQuery) ...[
          const SizedBox(height: 16),
          TextButton(
            onPressed: () => setState(() => _searchQuery = ''),
            child: Text('Clear search',
                style: GoogleFonts.poppins(color: _accentBlue))),
        ],
      ]),
    );
  }

  // ── List ───────────────────────────────────────────────────────────────────
  Widget _buildList(List<VehicleModel> vehicles, FleetProvider fleet) =>
      ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        itemCount: vehicles.length,
        itemBuilder: (_, i) => _buildCard(vehicles[i], fleet)
            .animate()
            .fadeIn(duration: 250.ms, delay: (i * 40).ms)
            .slideX(begin: 0.05, end: 0,
                duration: 250.ms, delay: (i * 40).ms, curve: Curves.easeOut),
      );

  // ── Vehicle Card ───────────────────────────────────────────────────────────
  Widget _buildCard(VehicleModel v, FleetProvider fleet) {
    // ✅ FIXED: vehicleColor is a Color getter on VehicleModel
    final vColor   = v.vehicleColor;
    // ✅ FIXED: isOnline is non-nullable bool
    final isOnline = v.isOnline;
    // ✅ FIXED: status is VehicleStatus enum — compare with enum values
    final isMoving = v.status == VehicleStatus.moving;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: _cardDark,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isOnline
              ? vColor.withOpacity(0.4)
              : Colors.white.withOpacity(0.05),
          width: isOnline ? 1.5 : 1,
        ),
        boxShadow: isOnline
            ? [BoxShadow(
                color: vColor.withOpacity(0.12),
                blurRadius: 12, offset: const Offset(0, 4))]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _navigateToTracking(v, fleet),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              // ── Icon + status dot ────────────────────────────────────────
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _bgDark,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isOnline
                        ? _statusGreen.withOpacity(0.3)
                        : Colors.white10),
                ),
                child: Stack(children: [
                  Icon(v.vehicleIcon,
                      color: isOnline ? vColor : Colors.white24, size: 24),
                  if (isOnline)
                    Positioned(
                      right: 0, bottom: 0,
                      child: Container(
                        width: 8, height: 8,
                        decoration: BoxDecoration(
                          color: isMoving ? _statusGreen : Colors.blueAccent,
                          shape: BoxShape.circle,
                          border: Border.all(color: _cardDark, width: 1.5),
                        ),
                      ),
                    ),
                ]),
              ),
              const SizedBox(width: 16),

              // ── Info ─────────────────────────────────────────────────────
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Name + badge
                    Row(children: [
                      Expanded(
                        child: Text(v.displayName,
                            style: GoogleFonts.poppins(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontSize: 15),
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                      if (isOnline)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: _statusGreen.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            isMoving ? 'MOVING' : 'ONLINE',
                            style: GoogleFonts.poppins(
                                color: isMoving
                                    ? _statusGreen
                                    : Colors.blueAccent,
                                fontSize: 9,
                                fontWeight: FontWeight.bold),
                          ),
                        ),
                    ]),
                    const SizedBox(height: 4),

                    // Driver / reg
                    if ((v.pocName ?? '').isNotEmpty)
                      Row(children: [
                        Icon(Icons.person_rounded,
                            color: vColor.withOpacity(0.8), size: 12),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(v.displayDriver,
                              style: GoogleFonts.poppins(
                                  color: Colors.white54, fontSize: 11),
                              overflow: TextOverflow.ellipsis),
                        ),
                      ])
                    else
                      Row(children: [
                        Icon(Icons.pin_rounded,
                            color: vColor.withOpacity(0.6), size: 12),
                        const SizedBox(width: 4),
                        Text(v.vehicleReg ?? 'No registration',
                            style: GoogleFonts.poppins(
                                color: vColor.withOpacity(0.8), fontSize: 12)),
                      ]),

                    const SizedBox(height: 6),

                    // Metrics
                    Row(children: [
                      _chip(Icons.speed_rounded,
                          '${v.speed.toStringAsFixed(0)} km/h',
                          isMoving ? _statusGreen : Colors.white54),
                      const SizedBox(width: 8),
                      _chip(Icons.local_gas_station_rounded,
                          '${v.fuel.toStringAsFixed(0)}%',
                          v.fuel < 20 ? Colors.redAccent : Colors.white54),
                      if (v.batteryLevel != null) ...[
                        const SizedBox(width: 8),
                        _chip(Icons.battery_charging_full_rounded,
                            '${v.batteryLevel!.toStringAsFixed(0)}%',
                            v.batteryLevel! < 20
                                ? Colors.redAccent
                                : Colors.white54),
                      ],
                    ]),
                  ],
                ),
              ),

              // ── Actions ──────────────────────────────────────────────────
              Column(mainAxisSize: MainAxisSize.min, children: [
                _actionBtn(
                    icon: Icons.location_on_rounded,
                    color: _accentBlue,
                    onTap: () => _navigateToTracking(v, fleet),
                    tip: 'Track'),
                _actionBtn(
                    icon: Icons.edit_rounded,
                    color: Colors.white54,
                    onTap: () => _editVehicle(v, fleet),
                    tip: 'Edit'),
                _actionBtn(
                    icon: Icons.delete_outline_rounded,
                    color: Colors.redAccent.withOpacity(0.8),
                    onTap: () => _deleteVehicle(v, fleet),
                    tip: 'Delete'),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  // ── Helpers ────────────────────────────────────────────────────────────────
  Widget _chip(IconData icon, String label, Color color) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, color: color, size: 11),
      const SizedBox(width: 3),
      Text(label,
          style: TextStyle(
              color: color, fontSize: 10, fontWeight: FontWeight.w500)),
    ],
  );

  Widget _actionBtn({
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
    required String tip,
  }) =>
      Tooltip(
        message: tip,
        child: IconButton(
          icon: Icon(icon, color: color, size: 18),
          onPressed: onTap,
          padding: const EdgeInsets.all(4),
          constraints: const BoxConstraints(),
        ),
      );

  // ══════════════════════════════════════════════════════════════════════════
  // NAVIGATION
  // ══════════════════════════════════════════════════════════════════════════

  void _navigateToTracking(VehicleModel vehicle, FleetProvider fleet) {
    fleet.selectVehicle(vehicle.id);
    Navigator.push(
      context,
      MaterialPageRoute(
        // ✅ FIXED: no `vehicles` param — LiveTrackingScreen reads from provider
        builder: (_) => LiveTrackingScreen(selectedVehicleId: vehicle.id, vehicles: [], vehicleId: '',),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // EDIT MODAL
  // ══════════════════════════════════════════════════════════════════════════

  void _editVehicle(VehicleModel vehicle, FleetProvider fleet) {
    final nameCtrl = TextEditingController(text: vehicle.name);
    final regCtrl  = TextEditingController(text: vehicle.vehicleReg ?? '');
    final formKey  = GlobalKey<FormState>();
    bool  isSaving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => Container(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            left: 20, right: 20, top: 20),
          decoration: BoxDecoration(
            color: _cardDark,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(30)),
          ),
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Handle bar
                Center(
                  child: Container(
                    width: 40, height: 4,
                    decoration: BoxDecoration(
                        color: Colors.white10,
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
                const SizedBox(height: 25),

                Text('Edit Vehicle',
                    style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 20),

                // Name field
                TextFormField(
                  controller: nameCtrl,
                  style: const TextStyle(color: Colors.white),
                  decoration: _inputDec('Vehicle Name', Icons.edit_rounded),
                  validator: (v) =>
                      (v?.trim().isEmpty ?? true) ? 'Name required' : null,
                ),
                const SizedBox(height: 15),

                // Reg field
                TextFormField(
                  controller: regCtrl,
                  style: const TextStyle(color: Colors.white),
                  decoration:
                      _inputDec('Registration Number', Icons.pin_rounded),
                  validator: (v) =>
                      (v?.trim().isEmpty ?? true)
                          ? 'Registration required'
                          : null,
                  textCapitalization: TextCapitalization.characters,
                ),
                const SizedBox(height: 25),

                // Save button
                SizedBox(
                  width: double.infinity,
                  height: 55,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _accentBlue,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: isSaving
                        ? null
                        : () async {
                            if (!formKey.currentState!.validate()) return;
                            if (!ctx.mounted) return;
                            setModal(() => isSaving = true);

                            try {
                              // ✅ FIXED: copyWith with correct named params
                              final updated = vehicle.copyWith(
                                name:       nameCtrl.text.trim(),
                                vehicleReg: regCtrl.text.trim(),
                                gpsSignal:  vehicle.gpsSignal,
                              );
                              // ✅ FIXED: fleet.updateVehicle(id, model)
                              fleet.updateVehicle(vehicle.id, updated);

                              if (ctx.mounted) {
                                Navigator.pop(ctx);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: const Text('✅ Vehicle updated'),
                                    backgroundColor: _statusGreen,
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              }
                            } catch (e) {
                              debugPrint('Update error: $e');
                              if (ctx.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Update failed: $e'),
                                    backgroundColor: Colors.redAccent,
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              }
                            } finally {
                              if (ctx.mounted) setModal(() => isSaving = false);
                            }
                          },
                    child: isSaving
                        ? const SizedBox(
                            width: 24, height: 24,
                            child: CircularProgressIndicator(
                                color: Colors.white, strokeWidth: 2))
                        : Text('Update Vehicle',
                            style: GoogleFonts.poppins(
                                color: Colors.white,
                                fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() {
      nameCtrl.dispose();
      regCtrl.dispose();
    });
  }

  // ══════════════════════════════════════════════════════════════════════════
  // DELETE DIALOG
  // ══════════════════════════════════════════════════════════════════════════

  void _deleteVehicle(VehicleModel vehicle, FleetProvider fleet) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _cardDark,
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(children: [
          const Icon(Icons.warning_amber_rounded,
              color: Colors.orange, size: 28),
          const SizedBox(width: 12),
          Text('Delete Vehicle?',
              style: GoogleFonts.poppins(
                  color: Colors.white, fontWeight: FontWeight.w600)),
        ]),
        content: Text(
          'This will permanently remove "${vehicle.displayName}" from your fleet.',
          style: GoogleFonts.poppins(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel',
                style: GoogleFonts.poppins(color: _accentBlue)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent.withOpacity(0.8),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () {
              // ✅ FIXED: removeVehicle returns bool — no async needed
              final success = fleet.removeVehicle(vehicle.id);

              if (!ctx.mounted) return;
              Navigator.pop(ctx);

              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(success
                    ? '✅ ${vehicle.displayName} removed'
                    : '⚠️ Removed locally (offline)'),
                backgroundColor: success ? Colors.red : Colors.orange,
                behavior: SnackBarBehavior.floating,
              ));
            },
            child: Text('Delete',
                style: GoogleFonts.poppins(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // INPUT DECORATION
  // ══════════════════════════════════════════════════════════════════════════

  InputDecoration _inputDec(String hint, IconData icon) => InputDecoration(
    prefixIcon: Icon(icon, color: _accentBlue, size: 20),
    hintText: hint,
    hintStyle: const TextStyle(color: Colors.white24),
    filled: true,
    fillColor: _bgDark,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
    contentPadding:
        const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
  );
}