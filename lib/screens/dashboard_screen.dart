// lib/screens/dashboard_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../providers/fleet_provider.dart';
import '../models/vehicle_model.dart';
import '../services/export_service.dart';
import '../services/location_service.dart';
import 'vehicle_list_screen.dart';
import 'profile_screen.dart';
import 'settings_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  static const _bg     = Color(0xff08080c);
  static const _card   = Color(0xff12121e);
  static const _blue   = Color(0xff3b82f6);
  static const _green  = Color(0xff10b981);
  static const _orange = Color(0xfff59e0b);
  static const _red    = Color(0xffef4444);

  bool _exporting = false;

  Future<void> _export(FleetProvider fleet) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      await ExportService().exportVehiclesToCSV(fleet.vehicles);
      if (!mounted) return;
      _snack('Fleet data exported ✅', _green);
    } catch (e) {
      if (!mounted) return;
      _snack('Export failed: $e', Colors.redAccent);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _snack(String msg, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg, style: GoogleFonts.poppins()),
      backgroundColor: color,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Consumer<FleetProvider>(
          builder: (_, fleet, __) => RefreshIndicator(
            color: _blue,
            backgroundColor: _card,
            onRefresh: () => fleet.refreshVehicles(force: true),
            child: CustomScrollView(
              slivers: [
                _appBar(fleet),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 100),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      const SizedBox(height: 20),
                      _statGrid(fleet),
                      const SizedBox(height: 24),

                      // ── Offline vehicles warning banner ──────────────────
                      // Shows only when some vehicles have been offline 1h+
                      if (fleet.longOfflineVehicles.isNotEmpty) ...[
                        _offlineBanner(fleet),
                        const SizedBox(height: 24),
                      ],

                      _analyticsRow(fleet),
                      const SizedBox(height: 24),
                      _quickActions(fleet),
                      const SizedBox(height: 24),
                      _recentAlerts(fleet),
                    ]),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const _AddVehicleScreen()),
        ),
        backgroundColor: _blue,
        icon: const Icon(Icons.add_rounded, color: Colors.white),
        label: Text('Add Vehicle',
            style: GoogleFonts.poppins(
                color: Colors.white, fontWeight: FontWeight.bold)),
      ),
    );
  }

  // ── App Bar ────────────────────────────────────────────────────────────────
  SliverAppBar _appBar(FleetProvider fleet) => SliverAppBar(
    backgroundColor: _bg,
    floating: true,
    snap: true,
    elevation: 0,
    titleSpacing: 0,
    leading: GestureDetector(
      onTap: () => Navigator.push(
          context, MaterialPageRoute(builder: (_) => const ProfileScreen())),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Container(
          decoration: BoxDecoration(
            color: _blue.withOpacity(0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _blue.withOpacity(0.2)),
          ),
          child: const Icon(Icons.person_rounded, color: _blue, size: 20),
        ),
      ),
    ),
    title: Row(children: [
      Container(
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
              colors: [Color(0xff1d4ed8), Color(0xff3b82f6)]),
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(Icons.location_on_rounded, color: Colors.white, size: 18),
      ),
      const SizedBox(width: 10),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('NVIQ Fleet', style: GoogleFonts.poppins(
            color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17)),
        Row(children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            width: 5, height: 5,
            decoration: BoxDecoration(
              color: fleet.isSocketConnected ? _green : Colors.orange,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            fleet.isSocketConnected ? 'Live' : 'Connecting...',
            style: GoogleFonts.poppins(
                color: fleet.isSocketConnected ? _green : Colors.orange,
                fontSize: 9),
          ),
        ]),
      ]),
    ]),
    actions: [
      IconButton(
        icon: _exporting
            ? const SizedBox(
                width: 18, height: 18,
                child: CircularProgressIndicator(
                    color: Colors.white54, strokeWidth: 2))
            : const Icon(Icons.download_rounded, color: Colors.white54),
        tooltip: 'Export CSV',
        onPressed: _exporting
            ? null
            : () => _export(
                Provider.of<FleetProvider>(context, listen: false)),
      ),
      IconButton(
        icon: const Icon(Icons.settings_rounded, color: Colors.white54),
        tooltip: 'Settings',
        onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const SettingsScreen())),
      ),
      const SizedBox(width: 4),
    ],
  );

  // ── Stat Grid ──────────────────────────────────────────────────────────────
  // "Online" uses backend isOnline (device.online === 1 from IOP GPS),
  // not the old 5-minute client-side timer.
  Widget _statGrid(FleetProvider fleet) {
    final items = [
      _S('Total',   '${fleet.totalVehicles}',    Icons.directions_car_rounded, _blue),
      _S('Online',  '${fleet.onlineVehicles}',   Icons.sensors_rounded,        _green),
      _S('Moving',  '${fleet.movingVehicles}',   Icons.speed_rounded,          _orange),
      _S('Alerts',  '${fleet.unreadAlertCount}', Icons.notifications_active_rounded,
          fleet.criticalAlertCount > 0 ? _red : Colors.amber),
    ];
    return GridView.count(
      crossAxisCount: 2, shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 12, mainAxisSpacing: 12,
      childAspectRatio: 1.55,
      children: items.asMap().entries.map((e) {
        final s = e.value;
        return Container(
          decoration: BoxDecoration(
            color: _card, borderRadius: BorderRadius.circular(20),
            border: Border.all(color: s.color.withOpacity(0.18)),
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                      color: s.color.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(10)),
                  child: Icon(s.icon, color: s.color, size: 18),
                ),
                Text(s.value, style: GoogleFonts.poppins(
                    color: s.color, fontSize: 30, fontWeight: FontWeight.bold)),
              ]),
              Text(s.label,
                  style: GoogleFonts.poppins(color: Colors.white54, fontSize: 12)),
            ],
          ),
        ).animate()
            .fadeIn(delay: (e.key * 80).ms)
            .slideY(begin: 0.08, end: 0, duration: 280.ms);
      }).toList(),
    );
  }

  // ── Offline Banner ─────────────────────────────────────────────────────────
  // Appears only when fleet.longOfflineVehicles is non-empty.
  // Shows each offline vehicle's reg, last known location, and offline duration.
  Widget _offlineBanner(FleetProvider fleet) {
    final offline = fleet.longOfflineVehicles;
    return Container(
      decoration: BoxDecoration(
        color: _red.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _red.withOpacity(0.3)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Header
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: Row(children: [
            const Icon(Icons.wifi_off_rounded, color: _red, size: 16),
            const SizedBox(width: 8),
            Text('${offline.length} vehicle${offline.length > 1 ? 's' : ''} offline',
                style: GoogleFonts.poppins(
                    color: _red, fontSize: 13, fontWeight: FontWeight.w600)),
          ]),
        ),
        const Divider(color: Colors.white10, height: 1),
        // Per-vehicle rows
        ...offline.map((v) => Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Row(children: [
            Icon(v.vehicleIcon, color: Colors.white38, size: 16),
            const SizedBox(width: 10),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(v.displayName, style: GoogleFonts.poppins(
                    color: Colors.white70, fontSize: 12,
                    fontWeight: FontWeight.w600)),
                Text(v.formattedLocation, style: GoogleFonts.poppins(
                    color: Colors.white38, fontSize: 10),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            )),
            // Offline duration badge
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                  color: _red.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(8)),
              child: Text(v.offlineLabel,
                  style: GoogleFonts.poppins(color: _red, fontSize: 9)),
            ),
          ]),
        )),
      ]),
    ).animate().fadeIn(duration: 300.ms);
  }

  // ── Analytics Row ──────────────────────────────────────────────────────────
  Widget _analyticsRow(FleetProvider fleet) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text("Today's Activity", style: GoogleFonts.poppins(
          color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      Row(children: [
        _analyticsCard('Avg Speed',
            '${fleet.avgSpeed.toStringAsFixed(0)} km/h',
            Icons.speed_rounded, _blue),
        const SizedBox(width: 12),
        _analyticsCard('Distance',
            '${fleet.totalDistance.toStringAsFixed(1)} km',
            Icons.route_rounded, _green),
        const SizedBox(width: 12),
        _analyticsCard('Trips', '${fleet.totalTrips}',
            Icons.trip_origin_rounded, Colors.purple),
      ]),
    ],
  );

  Widget _analyticsCard(
          String label, String value, IconData icon, Color color) =>
      Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
          decoration: BoxDecoration(
            color: _card, borderRadius: BorderRadius.circular(16),
            border: Border.all(color: color.withOpacity(0.15)),
          ),
          child: Column(children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 6),
            Text(value, style: GoogleFonts.poppins(
                color: Colors.white, fontSize: 13,
                fontWeight: FontWeight.bold)),
            Text(label, style: GoogleFonts.poppins(
                color: Colors.white38, fontSize: 9)),
          ]),
        ),
      );

  // ── Quick Actions ──────────────────────────────────────────────────────────
  Widget _quickActions(FleetProvider fleet) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Quick Actions', style: GoogleFonts.poppins(
          color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      Row(children: [
        _actionBtn('Fleet List', Icons.list_alt_rounded, Colors.teal, () =>
            Navigator.push(context,
                MaterialPageRoute(builder: (_) => const VehicleListScreen()))),
        const SizedBox(width: 12),
        _actionBtn('Add Vehicle', Icons.add_circle_rounded, _blue, () =>
            Navigator.push(context,
                MaterialPageRoute(builder: (_) => const _AddVehicleScreen()))),
      ]),
    ],
  );

  Widget _actionBtn(
          String label, IconData icon, Color color, VoidCallback onTap) =>
      Expanded(
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 16),
            decoration: BoxDecoration(
              color: color.withOpacity(0.1),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: color.withOpacity(0.3)),
            ),
            child: Column(children: [
              Icon(icon, color: color, size: 26),
              const SizedBox(height: 6),
              Text(label, style: GoogleFonts.poppins(
                  color: color, fontSize: 11,
                  fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      );

  // ── Recent Alerts ──────────────────────────────────────────────────────────
  Widget _recentAlerts(FleetProvider fleet) {
    final recent = fleet.alerts.take(5).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text('Recent Alerts', style: GoogleFonts.poppins(
            color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
        if (fleet.unreadAlertCount > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
                color: Colors.red.withOpacity(0.15),
                borderRadius: BorderRadius.circular(10)),
            child: Text('${fleet.unreadAlertCount} unread',
                style: GoogleFonts.poppins(
                    color: Colors.redAccent, fontSize: 10)),
          ),
      ]),
      const SizedBox(height: 12),
      if (recent.isEmpty)
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
              color: _card, borderRadius: BorderRadius.circular(16)),
          child: Center(
            child: Column(children: [
              const Icon(Icons.check_circle_outline_rounded,
                  color: Colors.white24, size: 36),
              const SizedBox(height: 8),
              Text('All clear — no alerts',
                  style: GoogleFonts.poppins(
                      color: Colors.white38, fontSize: 13)),
            ]),
          ),
        )
      else
        ...recent.map((a) => Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _card, borderRadius: BorderRadius.circular(14),
            border: Border.all(color: a.priorityColor.withOpacity(0.25)),
          ),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                  color: a.priorityColor.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(8)),
              child: Icon(a.theme.icon, color: a.priorityColor, size: 16),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(a.title, style: GoogleFonts.poppins(
                    color: Colors.white, fontSize: 13,
                    fontWeight: FontWeight.w600),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                Text('${a.vehicleReg} · ${a.timeAgo}',
                    style: GoogleFonts.poppins(
                        color: Colors.white38, fontSize: 10)),
              ]),
            ),
            if (!a.isRead)
              Container(
                width: 8, height: 8,
                decoration: BoxDecoration(
                    color: a.priorityColor, shape: BoxShape.circle),
              ),
          ]),
        )),
    ]);
  }
}

class _S {
  final String label, value;
  final IconData icon;
  final Color color;
  const _S(this.label, this.value, this.icon, this.color);
}

// ══════════════════════════════════════════════════════════════════════════════
// ADD VEHICLE SCREEN
// ══════════════════════════════════════════════════════════════════════════════
class _AddVehicleScreen extends StatefulWidget {
  const _AddVehicleScreen();
  @override
  State<_AddVehicleScreen> createState() => _AddVehicleScreenState();
}

class _AddVehicleScreenState extends State<_AddVehicleScreen> {
  static const _bg    = Color(0xff08080c);
  static const _card  = Color(0xff0f0f1a);
  static const _blue  = Color(0xff3b82f6);
  static const _green = Color(0xff10b981);

  final _formKey = GlobalKey<FormState>();
  final _name    = TextEditingController();
  final _reg     = TextEditingController();
  final _imei    = TextEditingController();
  final _poc     = TextEditingController();
  final _phone   = TextEditingController();

  String _type   = 'car';
  bool   _saving = false;

  final _types = [
    'car','truck','bike','auto','bus','van','ambulance','tractor'
  ];
  final _icons = <String, IconData>{
    'car':       Icons.directions_car_rounded,
    'truck':     Icons.local_shipping_rounded,
    'bike':      Icons.two_wheeler_rounded,
    'auto':      Icons.electric_rickshaw_rounded,
    'bus':       Icons.directions_bus_rounded,
    'van':       Icons.airport_shuttle_rounded,
    'ambulance': Icons.local_hospital_rounded,
    'tractor':   Icons.agriculture_rounded,
  };

  @override
  void dispose() {
    _name.dispose(); _reg.dispose(); _imei.dispose();
    _poc.dispose();  _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final fleet = Provider.of<FleetProvider>(context, listen: false);
      final pos   = await LocationService().getCurrentPosition();

      final vehicle = VehicleModel(
        id:         DateTime.now().millisecondsSinceEpoch.toString(),
        name:       _name.text.trim(),
        type:       VehicleType.values.firstWhere(
            (e) => e.name == _type, orElse: () => VehicleType.car),
        lat:        pos.lat,
        lng:        pos.lng,
        speed:      0,
        fuel:       100,
        heading:    0,
        status:     VehicleStatus.idle,
        lastUpdate: DateTime.now(),
        vehicleReg: _reg.text.trim().toUpperCase(),
        pocName:    _poc.text.trim().isEmpty ? null : _poc.text.trim(),
        pocContact: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
        isLive:     false,
        gpsSignal:  false,
        // ✅ New vehicle starts offline — backend flips this when the GPS
        // tracker connects and sends its first ping over TCP
        isOnline:   false,
      );

      final ok = await fleet.registerVehicleWithImei(
        vehicle: vehicle,
        imei:    _imei.text.trim(),
      );

      if (!mounted) return;
      Navigator.pop(context);

      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Row(children: [
          const Icon(Icons.check_circle_rounded, color: Colors.white),
          const SizedBox(width: 10),
          Expanded(child: Text(
            ok
                ? '${vehicle.name} added! Appears on map when GPS connects.'
                : '${vehicle.name} saved locally.',
            style: GoogleFonts.poppins(),
          )),
        ]),
        backgroundColor: ok ? _green : Colors.orange,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Failed: $e', style: GoogleFonts.poppins()),
        backgroundColor: Colors.redAccent,
        behavior: SnackBarBehavior.floating,
      ));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _card,
      appBar: AppBar(
        backgroundColor: _card,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded, color: Colors.white54),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Add Vehicle', style: GoogleFonts.poppins(
              color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
          Text('Fill details to enable GPS tracking',
              style: GoogleFonts.poppins(color: Colors.white38, fontSize: 11)),
        ]),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            // IMEI info banner
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xff1e3a5f),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _blue.withOpacity(0.3)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.gps_fixed_rounded, color: _blue, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('How IMEI connects your car',
                        style: GoogleFonts.poppins(
                            color: Colors.white, fontSize: 12,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text(
                      'Enter the 15-digit IMEI from your PT06 device label. '
                      'This permanently links the tracker to this vehicle. '
                      'Live location appears on the map automatically.',
                      style: GoogleFonts.poppins(
                          color: Colors.white60, fontSize: 11, height: 1.5),
                    ),
                  ]),
                ),
              ]),
            ),

            const SizedBox(height: 20),

            _lbl('Vehicle Name *'),
            _field(ctrl: _name, hint: 'e.g. My Swift Dzire',
                icon: Icons.directions_car_rounded,
                validator: (v) => v!.trim().isEmpty ? 'Required' : null),

            const SizedBox(height: 16),

            _lbl('Number Plate *'),
            _field(ctrl: _reg, hint: 'UP80AB1234',
                icon: Icons.pin_rounded,
                caps: TextCapitalization.characters,
                validator: (v) => v!.trim().isEmpty ? 'Required' : null),

            const SizedBox(height: 16),

            _lbl('GPS Device IMEI * (15 digits)'),
            TextFormField(
              controller: _imei,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(15),
              ],
              style: GoogleFonts.poppins(
                  color: Colors.white, fontSize: 16, letterSpacing: 2),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.gps_fixed_rounded,
                    color: _green, size: 20),
                hintText: '356218606576971',
                hintStyle: const TextStyle(
                    color: Colors.white12, letterSpacing: 2),
                suffixIcon: StatefulBuilder(
                  builder: (_, __) => Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Center(
                      widthFactor: 1,
                      child: Text('${_imei.text.length}/15',
                          style: TextStyle(
                              color: _imei.text.length == 15
                                  ? _green
                                  : Colors.white30,
                              fontSize: 11)),
                    ),
                  ),
                ),
                filled: true, fillColor: _bg,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide:
                        BorderSide(color: _green.withOpacity(0.5))),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide:
                        BorderSide(color: _green.withOpacity(0.4))),
                focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: _green, width: 2)),
                contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 16),
              ),
              onChanged: (_) => setState(() {}),
              validator: (v) {
                if (v == null || v.trim().isEmpty)
                  return 'IMEI required for GPS tracking';
                if (v.trim().length != 15) return 'Must be exactly 15 digits';
                return null;
              },
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(
                  '📍 Find on PT06 sticker, or send *#06# to device SIM',
                  style: GoogleFonts.poppins(
                      color: Colors.white38, fontSize: 10)),
            ),

            const SizedBox(height: 16),

            _lbl('Vehicle Type'),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: _types.map((t) => GestureDetector(
                  onTap: () => setState(() => _type = t),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: _type == t ? _blue : _bg,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                          color: _type == t ? _blue : Colors.white12),
                    ),
                    child: Row(children: [
                      Icon(_icons[t] ?? Icons.directions_car_rounded,
                          color: _type == t
                              ? Colors.white
                              : Colors.white38,
                          size: 14),
                      const SizedBox(width: 6),
                      Text(t[0].toUpperCase() + t.substring(1),
                          style: GoogleFonts.poppins(
                              color: _type == t
                                  ? Colors.white
                                  : Colors.white38,
                              fontSize: 11,
                              fontWeight: FontWeight.w600)),
                    ]),
                  ),
                )).toList(),
              ),
            ),

            const SizedBox(height: 16),
            _lbl('Driver / POC Name'),
            _field(ctrl: _poc, hint: 'Ramesh Kumar',
                icon: Icons.person_rounded),

            const SizedBox(height: 16),
            _lbl('Driver / POC Phone'),
            _field(ctrl: _phone, hint: '+91 9876543210',
                icon: Icons.phone_rounded,
                type: TextInputType.phone),

            const SizedBox(height: 32),

            SizedBox(
              width: double.infinity, height: 58,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _blue,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18)),
                  elevation: 0,
                ),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 22, height: 22,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2))
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.gps_fixed_rounded,
                              color: Colors.white, size: 18),
                          const SizedBox(width: 8),
                          Text('Register & Enable Tracking',
                              style: GoogleFonts.poppins(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15)),
                        ]),
              ),
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _lbl(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(t, style: GoogleFonts.poppins(
        color: Colors.white60, fontSize: 12, fontWeight: FontWeight.w500)),
  );

  Widget _field({
    required TextEditingController ctrl,
    required String hint,
    required IconData icon,
    TextInputType? type,
    TextCapitalization caps = TextCapitalization.words,
    String? Function(String?)? validator,
  }) =>
      TextFormField(
        controller: ctrl,
        keyboardType: type,
        textCapitalization: caps,
        style: GoogleFonts.poppins(color: Colors.white),
        decoration: InputDecoration(
          prefixIcon: Icon(icon, color: _blue, size: 20),
          hintText: hint,
          hintStyle:
              const TextStyle(color: Colors.white38, fontSize: 13),
          filled: true, fillColor: _bg,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        ),
        validator: validator,
      );
}