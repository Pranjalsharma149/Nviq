import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/fleet_provider.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with TickerProviderStateMixin {
  // ── Theme — matches DashboardScreen exactly ────────────────────────────────
  static const Color bgColor       = Color(0xff08080c);
  static const Color cardColor     = Color(0xff12121e);
  static const Color accentBlue    = Color(0xff3b82f6);
  static const Color statusGreen   = Color(0xff10b981);
  static const Color gradientStart = Color(0xff1e3a8a);
  static const Color gradientEnd   = Color(0xff3b82f6);

  // ── User role options ──────────────────────────────────────────────────────
  static const List<Map<String, dynamic>> _kRoles = [
    {'label': 'Fleet Owner',   'icon': Icons.business_center_rounded},
    {'label': 'Fleet Manager', 'icon': Icons.manage_accounts_rounded},
    {'label': 'Driver',        'icon': Icons.directions_car_rounded},
    {'label': 'Supervisor',    'icon': Icons.supervisor_account_rounded},
  ];

  // ── State ──────────────────────────────────────────────────────────────────
  bool   _isEditing     = false;
  bool   _isLoading     = false;
  bool   _isSavingPhoto = false;
  String _nviqId        = '';
  String _selectedRole  = 'Fleet Manager';
  String? _photoPath;

  // ── Controllers ────────────────────────────────────────────────────────────
  late TextEditingController _nameCtrl;
  late TextEditingController _emailCtrl;
  late TextEditingController _phoneCtrl;
  late TextEditingController _locationCtrl;

  // ── Animation ──────────────────────────────────────────────────────────────
  late AnimationController _fadeCtrl;
  late Animation<double>   _fadeAnim;

  // ── Prefs keys ─────────────────────────────────────────────────────────────
  static const String _kProfileKey = 'nviq_user_profile_v2';
  static const String _kNviqIdKey  = 'nviq_user_id';
  static const String _kPhotoKey   = 'nviq_profile_photo_path';

  @override
  void initState() {
    super.initState();
    _nameCtrl     = TextEditingController();
    _emailCtrl    = TextEditingController();
    _phoneCtrl    = TextEditingController();
    _locationCtrl = TextEditingController();

    _fadeCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 500));
    _fadeAnim = CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut);
    _fadeCtrl.forward();

    _loadProfile();
  }

  // ── Persistence ────────────────────────────────────────────────────────────

  Future<void> _loadProfile() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // Stable ID — generate once, save forever
      String? id = prefs.getString(_kNviqIdKey);
      if (id == null) {
        final ts = DateTime.now().millisecondsSinceEpoch % 100000;
        id = 'NV${ts.toString().padLeft(5, '0')}';
        await prefs.setString(_kNviqIdKey, id);
      }

      final savedPhoto = prefs.getString(_kPhotoKey);

      Map<String, dynamic> saved = {};
      final raw = prefs.getString(_kProfileKey);
      if (raw != null) {
        try { saved = Map<String, dynamic>.from(jsonDecode(raw)); } catch (_) {}
      }

      if (!mounted) return;
      setState(() {
        _nviqId            = id!;
        _photoPath         = savedPhoto;
        _nameCtrl.text     = saved['name']     ?? '';
        _emailCtrl.text    = saved['email']    ?? '';
        _phoneCtrl.text    = saved['phone']    ?? '';
        _locationCtrl.text = saved['location'] ?? '';
        _selectedRole      = saved['role']     ?? 'Fleet Manager';
      });
    } catch (e) {
      debugPrint('Profile load error: $e');
    }
  }

  Future<void> _saveProfile() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      _showSnack('Please enter your name', isError: true);
      return;
    }
    setState(() => _isLoading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kProfileKey, jsonEncode({
        'name'    : name,
        'email'   : _emailCtrl.text.trim(),
        'phone'   : _phoneCtrl.text.trim(),
        'location': _locationCtrl.text.trim(),
        'role'    : _selectedRole,
      }));

      if (mounted) {
        context.read<FleetProvider>().updateUserProfile(
          name    : name,
          email   : _emailCtrl.text.trim(),
          location: _locationCtrl.text.trim(),
        );
      }

      if (!mounted) return;
      _showSnack('Profile updated successfully');
      setState(() { _isEditing = false; _isLoading = false; });
    } catch (e) {
      if (mounted) {
        _showSnack('Failed to save: $e', isError: true);
        setState(() => _isLoading = false);
      }
    }
  }

  // ── Photo picker ───────────────────────────────────────────────────────────

  Future<void> _pickPhoto() async {
    final source = await _showImageSourceSheet();
    if (source == null) return;

    setState(() => _isSavingPhoto = true);
    try {
      final picker = ImagePicker();
      final XFile? picked = await picker.pickImage(
        source      : source,
        imageQuality: 80,
        maxWidth    : 600,
      );
      if (picked == null) { setState(() => _isSavingPhoto = false); return; }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kPhotoKey, picked.path);

      if (!mounted) return;
      setState(() { _photoPath = picked.path; _isSavingPhoto = false; });
      _showSnack('Profile photo updated');
    } catch (e) {
      if (mounted) {
        _showSnack('Could not update photo: $e', isError: true);
        setState(() => _isSavingPhoto = false);
      }
    }
  }

  Future<ImageSource?> _showImageSourceSheet() {
    return showModalBottomSheet<ImageSource>(
      context        : context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding   : const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color       : cardColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border.all(color: Colors.white.withOpacity(0.07)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width : 36, height: 4,
                decoration: BoxDecoration(
                    color: Colors.white12,
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
            const SizedBox(height: 18),
            Text('Update Profile Photo',
                style: GoogleFonts.poppins(
                    color: Colors.white, fontSize: 15,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 18),
            _sourceOption(Icons.camera_alt_rounded, 'Take a photo',
                () => Navigator.pop(ctx, ImageSource.camera)),
            const SizedBox(height: 10),
            _sourceOption(Icons.photo_library_rounded, 'Choose from gallery',
                () => Navigator.pop(ctx, ImageSource.gallery)),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _sourceOption(IconData icon, String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding   : const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        decoration: BoxDecoration(
          color       : bgColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withOpacity(0.07)),
        ),
        child: Row(
          children: [
            Icon(icon, color: accentBlue, size: 20),
            const SizedBox(width: 14),
            Text(label,
                style: GoogleFonts.poppins(color: Colors.white, fontSize: 14)),
          ],
        ),
      ),
    );
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Row(children: [
        Icon(
          isError ? Icons.error_outline : Icons.check_circle_outline,
          color: Colors.white, size: 17,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(msg,
              style: GoogleFonts.poppins(color: Colors.white, fontSize: 13)),
        ),
      ]),
      backgroundColor: isError ? Colors.red.shade700 : statusGreen,
      behavior       : SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  void _cancelEdit() {
    _loadProfile();
    setState(() => _isEditing = false);
  }

  String _initials() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return '?';
    final parts = name.split(' ').where((p) => p.isNotEmpty).toList();
    if (parts.length == 1) return parts[0][0].toUpperCase();
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _locationCtrl.dispose();
    _fadeCtrl.dispose();
    super.dispose();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // BUILD
  // ══════════════════════════════════════════════════════════════════════════

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgColor,
      appBar: _buildAppBar(),
      body: FadeTransition(
        opacity: _fadeAnim,
        child: Consumer<FleetProvider>(
          builder: (_, fleet, __) => SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 48),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildAvatarCard(),
                const SizedBox(height: 24),
                _buildVehiclesCard(fleet),
                const SizedBox(height: 24),
                _sectionLabel('Contact Information'),
                const SizedBox(height: 12),
                _field(icon: Icons.person_outline_rounded,
                    label: 'Full Name',
                    ctrl : _nameCtrl,
                    hint : 'Your full name'),
                _field(icon: Icons.phone_android_rounded,
                    label: 'Mobile Number',
                    ctrl : _phoneCtrl,
                    hint : '+91 98765 43210',
                    keyboard: TextInputType.phone),
                _field(icon: Icons.email_outlined,
                    label: 'Email Address',
                    ctrl : _emailCtrl,
                    hint : 'you@email.com',
                    keyboard: TextInputType.emailAddress),
                _field(icon: Icons.location_on_outlined,
                    label: 'Your Location',
                    ctrl : _locationCtrl,
                    hint : 'City, State'),
                const SizedBox(height: 24),
                _sectionLabel('Account'),
                const SizedBox(height: 12),
                _buildRoleCard(),
                const SizedBox(height: 10),
                _infoTile(
                    icon : Icons.fingerprint_rounded,
                    label: 'NVIQ User ID',
                    value: _nviqId.isEmpty ? '—' : _nviqId),
                const SizedBox(height: 28),
                if (_isEditing) ...[
                  _primaryBtn('Save Changes', _isLoading ? null : _saveProfile,
                      loading: _isLoading),
                  const SizedBox(height: 10),
                  _ghostBtn('Cancel', _cancelEdit),
                  const SizedBox(height: 10),
                ],
                _dangerBtn(),
                const SizedBox(height: 32),
                Center(
                  child: Text('NVIQ Fleet Manager v2.1.7',
                      style: GoogleFonts.poppins(
                          color: Colors.white24, fontSize: 11)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── AppBar ─────────────────────────────────────────────────────────────────

  PreferredSizeWidget _buildAppBar() => AppBar(
        backgroundColor: bgColor,
        elevation      : 0,
        centerTitle    : true,
        leading: IconButton(
          icon     : const Icon(Icons.arrow_back_ios_new,
              color: Colors.white, size: 20),
          onPressed: () => Navigator.maybePop(context),
        ),
        title: Text('My Profile',
            style: GoogleFonts.poppins(
                color: Colors.white, fontWeight: FontWeight.bold,
                fontSize: 18)),
        actions: [
          if (!_isEditing)
            TextButton.icon(
              onPressed: () => setState(() => _isEditing = true),
              icon : const Icon(Icons.edit_outlined,
                  color: accentBlue, size: 15),
              label: Text('Edit',
                  style: GoogleFonts.poppins(
                      color: accentBlue, fontSize: 13)),
            ),
          if (_isEditing && !_isLoading)
            TextButton(
              onPressed: _saveProfile,
              child: Text('Save',
                  style: GoogleFonts.poppins(
                      color     : statusGreen,
                      fontSize  : 13,
                      fontWeight: FontWeight.w600)),
            ),
        ],
      );

  // ── Avatar card ────────────────────────────────────────────────────────────

  Widget _buildAvatarCard() => Container(
        padding   : const EdgeInsets.all(22),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin : Alignment.topLeft,
            end   : Alignment.bottomRight,
            colors: [Color(0xff111827), Color(0xff0d1526)],
          ),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: accentBlue.withOpacity(0.2)),
        ),
        child: Row(
          children: [
            // ── Photo circle ──────────────────────────────────────────
            GestureDetector(
              onTap: _pickPhoto,
              child: Stack(
                children: [
                  Container(
                    width : 84,
                    height: 84,
                    decoration: BoxDecoration(
                      shape   : BoxShape.circle,
                      gradient: const LinearGradient(
                          colors: [gradientStart, gradientEnd]),
                      border: Border.all(
                          color: accentBlue.withOpacity(0.4), width: 2.5),
                    ),
                    child: ClipOval(
                      child: _isSavingPhoto
                          ? const Center(
                              child: SizedBox(
                                  width: 22, height: 22,
                                  child: CircularProgressIndicator(
                                      color: Colors.white, strokeWidth: 2)))
                          : _photoPath != null &&
                                  File(_photoPath!).existsSync()
                              ? Image.file(File(_photoPath!), fit: BoxFit.cover)
                              : Center(
                                  child: Text(_initials(),
                                      style: GoogleFonts.poppins(
                                          color     : Colors.white,
                                          fontSize  : 28,
                                          fontWeight: FontWeight.bold)),
                                ),
                    ),
                  ),
                  // Camera badge
                  Positioned(
                    bottom: 2, right: 2,
                    child: Container(
                      padding   : const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color : accentBlue,
                        shape : BoxShape.circle,
                        border: Border.all(color: bgColor, width: 1.5),
                      ),
                      child: const Icon(Icons.camera_alt_rounded,
                          color: Colors.white, size: 11),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 18),

            // ── Name + role + ID ──────────────────────────────────────
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_isEditing)
                    TextField(
                      controller: _nameCtrl,
                      style     : GoogleFonts.poppins(
                          color: Colors.white, fontSize: 18,
                          fontWeight: FontWeight.bold),
                      decoration: InputDecoration(
                        border        : InputBorder.none,
                        hintText      : 'Your name',
                        hintStyle     : const TextStyle(
                            color: Colors.white38, fontSize: 18),
                        isDense       : true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    )
                  else
                    Text(
                      _nameCtrl.text.isEmpty ? 'Tap Edit to set up'
                          : _nameCtrl.text,
                      style: GoogleFonts.poppins(
                        color     : _nameCtrl.text.isEmpty
                            ? Colors.white38 : Colors.white,
                        fontSize  : 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  const SizedBox(height: 3),
                  Text(_selectedRole,
                      style: GoogleFonts.poppins(
                          color: Colors.white54, fontSize: 12)),
                  const SizedBox(height: 8),
                  if (_nviqId.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color : accentBlue.withOpacity(0.14),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: accentBlue.withOpacity(0.3)),
                      ),
                      child: Text(_nviqId,
                          style: GoogleFonts.poppins(
                              color     : accentBlue,
                              fontSize  : 11,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.8)),
                    ),
                ],
              ),
            ),
          ],
        ),
      );

  // ── Vehicles card ──────────────────────────────────────────────────────────

  Widget _buildVehiclesCard(FleetProvider fleet) {
    final total = fleet.totalVehicles;
    final live  = fleet.liveVehicles;
    final idle  = fleet.idleVehicles;

    return Container(
      padding   : const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color       : cardColor,
        borderRadius: BorderRadius.circular(20),
        border      : Border.all(color: accentBlue.withOpacity(0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row
          Row(
            children: [
              Icon(Icons.directions_car_rounded, color: accentBlue, size: 17),
              const SizedBox(width: 8),
              Text('My Vehicles',
                  style: GoogleFonts.poppins(
                      color: Colors.white, fontSize: 14,
                      fontWeight: FontWeight.w600)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: total == 0
                      ? Colors.white10
                      : statusGreen.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  total == 0 ? 'None yet' : '$total registered',
                  style: GoogleFonts.poppins(
                      color: total == 0 ? Colors.white38 : statusGreen,
                      fontSize: 11, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),

          if (total > 0) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                _miniCount('Live',  '$live',  statusGreen),
                const SizedBox(width: 8),
                _miniCount('Idle',  '$idle',  Colors.orange),
                const SizedBox(width: 8),
                _miniCount('Total', '$total', accentBlue),
              ],
            ),
          ] else ...[
            const SizedBox(height: 10),
            Text(
              'Add vehicles from the Dashboard — they will appear here.',
              style: GoogleFonts.poppins(color: Colors.white38, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }

  Widget _miniCount(String label, String value, Color color) => Expanded(
        child: Container(
          padding   : const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color       : bgColor,
            borderRadius: BorderRadius.circular(12),
            border      : Border.all(color: color.withOpacity(0.2)),
          ),
          child: Column(
            children: [
              Text(value,
                  style: GoogleFonts.poppins(
                      color: color, fontSize: 18,
                      fontWeight: FontWeight.bold)),
              Text(label,
                  style: GoogleFonts.poppins(
                      color: Colors.white38, fontSize: 10)),
            ],
          ),
        ),
      );

  // ── Role card ──────────────────────────────────────────────────────────────

  Widget _buildRoleCard() => Container(
        padding   : const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color       : cardColor,
          borderRadius: BorderRadius.circular(16),
          border      : Border.all(
            color: _isEditing
                ? accentBlue.withOpacity(0.3)
                : Colors.white.withOpacity(0.06),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.work_outline_rounded, color: accentBlue, size: 17),
                const SizedBox(width: 8),
                Text('I am a',
                    style: GoogleFonts.poppins(
                        color: Colors.white54, fontSize: 12)),
              ],
            ),
            const SizedBox(height: 12),
            if (_isEditing)
              Wrap(
                spacing   : 8,
                runSpacing: 8,
                children  : _kRoles.map((r) {
                  final selected = _selectedRole == r['label'];
                  return GestureDetector(
                    onTap: () => setState(() => _selectedRole = r['label']),
                    child: AnimatedContainer(
                      duration : const Duration(milliseconds: 160),
                      padding  : const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: selected
                            ? accentBlue.withOpacity(0.18) : bgColor,
                        borderRadius: BorderRadius.circular(30),
                        border: Border.all(
                          color: selected
                              ? accentBlue
                              : Colors.white.withOpacity(0.1),
                          width: selected ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(r['icon'] as IconData,
                              color: selected ? accentBlue : Colors.white38,
                              size : 14),
                          const SizedBox(width: 6),
                          Text(r['label'] as String,
                              style: GoogleFonts.poppins(
                                color     : selected
                                    ? accentBlue : Colors.white54,
                                fontSize  : 12,
                                fontWeight: selected
                                    ? FontWeight.w600 : FontWeight.normal,
                              )),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              )
            else
              Row(
                children: [
                  Icon(
                    _kRoles.firstWhere(
                      (r) => r['label'] == _selectedRole,
                      orElse: () => _kRoles[0],
                    )['icon'] as IconData,
                    color: accentBlue,
                    size : 15,
                  ),
                  const SizedBox(width: 8),
                  Text(_selectedRole,
                      style: GoogleFonts.poppins(
                          color: Colors.white, fontSize: 14,
                          fontWeight: FontWeight.w500)),
                ],
              ),
          ],
        ),
      );

  // ── Section label ──────────────────────────────────────────────────────────

  Widget _sectionLabel(String title) => Row(
        children: [
          Container(
            width : 3, height: 16,
            decoration: BoxDecoration(
                color: accentBlue, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(width: 10),
          Text(title,
              style: GoogleFonts.poppins(
                  color: Colors.white, fontSize: 14,
                  fontWeight: FontWeight.w600)),
        ],
      );

  // ── Editable field ─────────────────────────────────────────────────────────

  Widget _field({
    required IconData              icon,
    required String                label,
    required TextEditingController ctrl,
    String                         hint    = '',
    TextInputType                  keyboard = TextInputType.text,
  }) =>
      Container(
        margin    : const EdgeInsets.only(bottom: 10),
        padding   : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color       : cardColor,
          borderRadius: BorderRadius.circular(16),
          border      : Border.all(
            color: _isEditing
                ? accentBlue.withOpacity(0.28)
                : Colors.white.withOpacity(0.06),
          ),
        ),
        child: Row(
          children: [
            Icon(icon, color: accentBlue, size: 18),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: GoogleFonts.poppins(
                          color: Colors.white38, fontSize: 10)),
                  const SizedBox(height: 3),
                  if (_isEditing)
                    TextField(
                      controller  : ctrl,
                      keyboardType: keyboard,
                      style       : GoogleFonts.poppins(
                          color: Colors.white, fontSize: 14),
                      decoration: InputDecoration(
                        hintText      : hint,
                        hintStyle     : const TextStyle(color: Colors.white24),
                        border        : InputBorder.none,
                        isDense       : true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    )
                  else
                    Text(
                      ctrl.text.isEmpty ? 'Not set' : ctrl.text,
                      style: GoogleFonts.poppins(
                        color     : ctrl.text.isEmpty
                            ? Colors.white24 : Colors.white,
                        fontSize  : 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                ],
              ),
            ),
            if (_isEditing)
              const Icon(Icons.edit, color: Colors.white12, size: 12),
          ],
        ),
      );

  Widget _infoTile({
    required IconData icon,
    required String   label,
    required String   value,
  }) =>
      Container(
        padding   : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color       : cardColor,
          borderRadius: BorderRadius.circular(16),
          border      : Border.all(color: Colors.white.withOpacity(0.05)),
        ),
        child: Row(
          children: [
            Icon(icon, color: statusGreen, size: 18),
            const SizedBox(width: 14),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: GoogleFonts.poppins(
                        color: Colors.white38, fontSize: 10)),
                const SizedBox(height: 3),
                Text(value,
                    style: GoogleFonts.poppins(
                        color: Colors.white, fontSize: 14,
                        fontWeight: FontWeight.w500)),
              ],
            ),
          ],
        ),
      );

  // ── Action buttons ─────────────────────────────────────────────────────────

  Widget _primaryBtn(String label, VoidCallback? onTap,
          {bool loading = false}) =>
      SizedBox(
        width : double.infinity,
        height: 52,
        child : ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: accentBlue,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16)),
            elevation: 0,
          ),
          onPressed: onTap,
          child: loading
              ? const SizedBox(
                  width: 20, height: 20,
                  child: CircularProgressIndicator(
                      color: Colors.white, strokeWidth: 2))
              : Text(label,
                  style: GoogleFonts.poppins(
                      color: Colors.white, fontWeight: FontWeight.w600,
                      fontSize: 14)),
        ),
      );

  Widget _ghostBtn(String label, VoidCallback onTap) => SizedBox(
        width : double.infinity,
        height: 52,
        child : OutlinedButton(
          style: OutlinedButton.styleFrom(
            side : BorderSide(color: Colors.white.withOpacity(0.15)),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16)),
          ),
          onPressed: onTap,
          child: Text(label,
              style: GoogleFonts.poppins(
                  color: Colors.white54, fontSize: 14)),
        ),
      );

  Widget _dangerBtn() => SizedBox(
        width : double.infinity,
        height: 52,
        child : OutlinedButton.icon(
          onPressed: _showLogoutDialog,
          icon : const Icon(Icons.logout_rounded,
              color: Colors.redAccent, size: 17),
          label: Text('Logout',
              style: GoogleFonts.poppins(
                  color: Colors.redAccent, fontWeight: FontWeight.w600,
                  fontSize: 14)),
          style: OutlinedButton.styleFrom(
            side : const BorderSide(color: Colors.redAccent),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16)),
          ),
        ),
      );

  // ── Logout dialog ──────────────────────────────────────────────────────────

  void _showLogoutDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: cardColor,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20)),
        title: Row(children: [
          const Icon(Icons.logout_rounded, color: Colors.redAccent, size: 22),
          const SizedBox(width: 12),
          Text('Logout?',
              style: GoogleFonts.poppins(
                  color: Colors.white, fontWeight: FontWeight.w600)),
        ]),
        content: Text(
          'You will need to log in again to access your fleet.',
          style: GoogleFonts.poppins(color: Colors.white60, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Stay',
                style: GoogleFonts.poppins(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () {
              // Capture before pop to avoid stale context
              final messenger = ScaffoldMessenger.of(context);
              Navigator.pop(ctx);
              Navigator.pop(context);
              messenger.showSnackBar(
                const SnackBar(content: Text('Logged out successfully')),
              );
            },
            child: Text('Logout',
                style: GoogleFonts.poppins(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}