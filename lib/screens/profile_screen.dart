// lib/screens/profile_screen.dart
//
// 🔥 ENTERPRISE PROFILE SCREEN — Dark & Light Mode Ready
// ✅ v2.1 — Profile Gate + User-Scoped Vehicle Visibility
//
// KEY CHANGES:
//   ✅ Profile MUST be saved before vehicles can be added (gate enforced here
//      AND via isNviqProfileComplete() used by DashboardScreen FAB)
//   ✅ On first save, loadUserVehicles(nviqId) is called so the provider
//      immediately scopes storage to this user
//   ✅ On logout, clearUserVehicles(nviqId) wipes local cache for this user
//   ✅ _isProfileComplete getter exposed via _profileComplete flag so the UI
//      can show the "complete your profile" banner on the dashboard
//   ✅ All colors via AppColorScheme (theme-aware)

import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';

import '../providers/app_settings_provider.dart';
import '../providers/fleet_provider.dart';
import '../services/api_service.dart';
import '../services/auth_helper.dart';
import '../config/app_config.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with TickerProviderStateMixin {

  // ── Accent colors (non-theme, always the same) ─────────────────────────────
  static const Color _accentBlue    = Color(0xff3b82f6);
  static const Color _statusGreen   = Color(0xff10b981);
  static const Color _gradientStart = Color(0xff1e3a8a);
  static const Color _gradientEnd   = Color(0xff3b82f6);

  // ── User role options ──────────────────────────────────────────────────────
  static const List<Map<String, dynamic>> _kRoles = [
    {'label': 'Fleet Owner',   'icon': Icons.business_center_rounded,   'api': 'owner'},
    {'label': 'Fleet Manager', 'icon': Icons.manage_accounts_rounded,   'api': 'fleet_manager'},
    {'label': 'Driver',        'icon': Icons.directions_car_rounded,    'api': 'driver'},
    {'label': 'Supervisor',    'icon': Icons.supervisor_account_rounded,'api': 'supervisor'},
  ];

  static const _roleFromApi = {
    'owner':         'Fleet Owner',
    'fleet_manager': 'Fleet Manager',
    'driver':        'Driver',
    'supervisor':    'Supervisor',
    'admin':         'Fleet Manager',
    'dispatcher':    'Fleet Manager',
    'operations':    'Fleet Manager',
  };

  // ── State ──────────────────────────────────────────────────────────────────
  bool    _isEditing      = false;
  bool    _isLoading      = false;
  bool    _isSavingPhoto  = false;
  bool    _profileComplete = false; // true once name has been saved at least once
  String  _nviqId         = '';
  String  _selectedRole   = 'Fleet Manager';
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
  static const String _kProfileKey       = 'nviq_user_profile_v2';
  static const String _kNviqIdKey        = 'nviq_user_id';
  static const String _kPhotoFileNameKey = 'nviq_profile_photo_filename';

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

  // ══════════════════════════════════════════════════════════════════════════
  // PERSISTENCE & BACKEND SYNC
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _loadProfile() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // ── Resolve / generate nviqId ────────────────────────────────────────
      String? id = prefs.getString(_kNviqIdKey);
      if (id == null || id.isEmpty) {
        final ts = DateTime.now().millisecondsSinceEpoch % 100000;
        id = 'NV${ts.toString().padLeft(5, '0')}';
        await prefs.setString(_kNviqIdKey, id);
      }

      // ── Load saved photo ─────────────────────────────────────────────────
      final photoFileName = prefs.getString(_kPhotoFileNameKey);
      String? fullPath;
      if (photoFileName != null && photoFileName.isNotEmpty) {
        final dir  = await getApplicationDocumentsDirectory();
        final file = File('${dir.path}/$photoFileName');
        if (await file.exists()) fullPath = file.path;
      }

      // ── Load saved profile data ──────────────────────────────────────────
      Map<String, dynamic> saved = {};
      final raw = prefs.getString(_kProfileKey);
      if (raw != null && raw.isNotEmpty) {
        try { saved = Map<String, dynamic>.from(jsonDecode(raw)); } catch (_) {}
      }

      if (!mounted) return;

      final savedName = (saved['name'] as String?)?.trim() ?? '';

      setState(() {
        _nviqId            = id!;
        _photoPath         = fullPath;
        _nameCtrl.text     = savedName;
        _emailCtrl.text    = (saved['email']    as String?) ?? '';
        _phoneCtrl.text    = (saved['phone']    as String?) ?? '';
        _locationCtrl.text = (saved['location'] as String?) ?? '';
        _selectedRole      = (saved['role']     as String?) ?? 'Fleet Manager';
        _profileComplete   = savedName.isNotEmpty;

        // If profile was already completed on a previous session, open in
        // read mode; otherwise open directly in edit mode so the user knows
        // they must fill it in.
        if (!_profileComplete) _isEditing = true;
      });

      // ── Scope provider to this user right away ───────────────────────────
      if (_profileComplete && mounted) {
        context.read<FleetProvider>().loadUserVehicles(_nviqId);
      }

      _syncProfileWithBackend();
    } catch (e) {
      debugPrint('Profile load error: $e');
    }
  }

  Future<void> _syncProfileWithBackend() async {
    try {
      final profile = await ApiService().fetchUserProfile();
      if (profile.isEmpty || !mounted) return;

      final name = _buildName(
        profile['firstName'] as String?,
        profile['lastName']  as String?,
        profile['name']      as String?,
      );

      setState(() {
        if (name.isNotEmpty)              _nameCtrl.text     = name;
        if (profile['email']    != null)  _emailCtrl.text    = profile['email']    as String;
        if (profile['phone']    != null)  _phoneCtrl.text    = profile['phone']    as String;
        if (profile['location'] != null)  _locationCtrl.text = profile['location'] as String;
        if (profile['role']     != null) {
          _selectedRole = _roleFromApi[profile['role']] ?? 'Fleet Manager';
        }
        _profileComplete = _nameCtrl.text.isNotEmpty;
      });
      await _saveProfileLocally();
    } catch (e) {
      debugPrint('Backend sync failed: $e');
    }
  }

  String _buildName(String? firstName, String? lastName, String? fullName) {
    if (firstName != null && firstName.isNotEmpty) {
      return '$firstName ${lastName ?? ''}'.trim();
    }
    return fullName ?? '';
  }

  Future<void> _saveProfileLocally() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kProfileKey, jsonEncode({
      'name':     _nameCtrl.text.trim(),
      'email':    _emailCtrl.text.trim(),
      'phone':    _phoneCtrl.text.trim(),
      'location': _locationCtrl.text.trim(),
      'role':     _selectedRole,
    }));
  }

  Future<void> _saveProfile() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      _showSnack('Please enter your name to unlock vehicle registration',
          isError: true);
      return;
    }

    final email = _emailCtrl.text.trim();
    if (email.isNotEmpty && !email.contains('@')) {
      _showSnack('Please enter a valid email address', isError: true);
      return;
    }

    setState(() => _isLoading = true);

    final fleet = context.read<FleetProvider>();

    try {
      await _saveProfileLocally();

      // ── Notify provider: re-scope vehicle storage to this user ───────────
      await fleet.updateUserProfile(
        name:     name,
        email:    email,
        location: _locationCtrl.text.trim(),
        plan:     _selectedRole,
      );

      // ── Load this user's vehicles now that profile is confirmed ──────────
      if (_nviqId.isNotEmpty) {
        await fleet.loadUserVehicles(_nviqId);
      }

      // ── Sync to backend (fire-and-forget) ────────────────────────────────
      final phone    = _phoneCtrl.text.trim();
      final location = _locationCtrl.text.trim();
      () async {
        try {
          await ApiService().updateUserProfile(name: name, email: email, phone: phone, location: location);
        } catch (e) {
          debugPrint('Profile backend sync: $e');
        }
      }();

      if (!mounted) return;

      final wasFirstSave = !_profileComplete;

      setState(() {
        _isEditing       = false;
        _isLoading       = false;
        _profileComplete = true;
      });

      _showSnack(
        wasFirstSave
            ? '🎉 Profile created! You can now add vehicles.'
            : 'Profile updated successfully',
      );
    } catch (e) {
      if (mounted) {
        _showSnack('Failed to save: ${e.toString()}', isError: true);
        setState(() => _isLoading = false);
      }
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PHOTO PICKER
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _pickPhoto() async {
    final source = await _showImageSourceSheet();
    if (source == null) return;

    setState(() => _isSavingPhoto = true);
    try {
      final picker = ImagePicker();
      final XFile? picked = await picker.pickImage(
        source:       source,
        imageQuality: 80,
        maxWidth:     600,
      );
      if (picked == null) { setState(() => _isSavingPhoto = false); return; }

      final dir        = await getApplicationDocumentsDirectory();
      final fileName   = 'profile_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final savedImage = await File(picked.path).copy('${dir.path}/$fileName');

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kPhotoFileNameKey, fileName);

      if (!mounted) return;
      setState(() { _photoPath = savedImage.path; _isSavingPhoto = false; });
      _showSnack('Profile photo updated');
    } catch (e) {
      if (mounted) {
        _showSnack('Could not update photo: ${e.toString()}', isError: true);
        setState(() => _isSavingPhoto = false);
      }
    }
  }

  Future<ImageSource?> _showImageSourceSheet() {
    final c = AppColors.of(context);
    return showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border.all(color: c.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 36, height: 4,
                decoration: BoxDecoration(
                    color: c.border,
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
            const SizedBox(height: 18),
            Text('Update Profile Photo',
                style: GoogleFonts.poppins(
                    color: c.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 18),
            _sourceOption(ctx, c, Icons.camera_alt_rounded, 'Take a photo',
                () => Navigator.pop(ctx, ImageSource.camera)),
            const SizedBox(height: 10),
            _sourceOption(ctx, c, Icons.photo_library_rounded,
                'Choose from gallery',
                () => Navigator.pop(ctx, ImageSource.gallery)),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _sourceOption(BuildContext ctx, AppColorScheme c,
      IconData icon, String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        decoration: BoxDecoration(
          color: c.bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: c.border),
        ),
        child: Row(children: [
          Icon(icon, color: _accentBlue, size: 20),
          const SizedBox(width: 14),
          Text(label,
              style: GoogleFonts.poppins(color: c.textPrimary, fontSize: 14)),
        ]),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // LOGOUT
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _logout() async {
    await AuthHelper.logout(context);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // HELPERS
  // ══════════════════════════════════════════════════════════════════════════

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Row(children: [
        Icon(isError ? Icons.error_outline : Icons.check_circle_outline,
            color: Colors.white, size: 17),
        const SizedBox(width: 10),
        Expanded(
          child: Text(msg,
              style: GoogleFonts.poppins(color: Colors.white, fontSize: 13)),
        ),
      ]),
      backgroundColor: isError ? Colors.red.shade700 : _statusGreen,
      behavior: SnackBarBehavior.floating,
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
    final c = AppColors.of(context);

    return Scaffold(
      backgroundColor: c.bg,
      appBar: _buildAppBar(c),
      body: FadeTransition(
        opacity: _fadeAnim,
        child: Consumer<FleetProvider>(
          builder: (_, fleet, __) => SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 48),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [

                // ── Profile Gate Banner ──────────────────────────────────
                // Shown only when the user hasn't completed their profile yet.
                // This is also the first thing they see after a fresh install.
                if (!_profileComplete) ...[
                  _buildGateBanner(c),
                  const SizedBox(height: 20),
                ],

                _buildAvatarCard(c),
                const SizedBox(height: 24),
                _buildVehiclesCard(c, fleet),
                const SizedBox(height: 24),
                _sectionLabel('Contact Information', c),
                const SizedBox(height: 12),
                _field(c: c, icon: Icons.person_outline_rounded,
                    label: 'Full Name *', ctrl: _nameCtrl,
                    hint: 'Your full name (required to add vehicles)'),
                _field(c: c, icon: Icons.phone_android_rounded,
                    label: 'Mobile Number', ctrl: _phoneCtrl,
                    hint: '+91 98765 43210',
                    keyboard: TextInputType.phone),
                _field(c: c, icon: Icons.email_outlined,
                    label: 'Email Address', ctrl: _emailCtrl,
                    hint: 'you@email.com',
                    keyboard: TextInputType.emailAddress),
                _field(c: c, icon: Icons.location_on_outlined,
                    label: 'Your Location', ctrl: _locationCtrl,
                    hint: 'City, State'),
                const SizedBox(height: 24),
                _sectionLabel('Account', c),
                const SizedBox(height: 12),
                _buildRoleCard(c),
                const SizedBox(height: 10),
                _infoTile(c: c,
                    icon: Icons.fingerprint_rounded,
                    label: 'NVIQ User ID',
                    value: _nviqId.isEmpty ? '—' : _nviqId),
                const SizedBox(height: 28),
                if (_isEditing) ...[
                  _primaryBtn('Save Profile & Unlock Vehicles',
                      _isLoading ? null : _saveProfile,
                      loading: _isLoading, c: c),
                  const SizedBox(height: 10),
                  if (_profileComplete)
                    _ghostBtn('Cancel', _cancelEdit, c),
                  const SizedBox(height: 10),
                ],
                if (!_isEditing && _profileComplete) ...[
                  const SizedBox(height: 8),
                  _dangerBtn(c),
                ],
                const SizedBox(height: 32),
                Center(
                  child: Text('NVIQ Fleet Manager v${AppConfig.appVersion}',
                      style: GoogleFonts.poppins(
                          color: c.textMuted, fontSize: 11)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // GATE BANNER
  // ══════════════════════════════════════════════════════════════════════════

  Widget _buildGateBanner(AppColorScheme c) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [
            _accentBlue.withOpacity(0.18),
            _statusGreen.withOpacity(0.10),
          ]),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _accentBlue.withOpacity(0.40)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: _accentBlue.withOpacity(0.18),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.lock_outline_rounded,
                  color: _accentBlue, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Complete your profile first',
                      style: GoogleFonts.poppins(
                          color: _accentBlue,
                          fontSize: 13,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(
                    'You must save your name before you can register '
                    'or view vehicles. This ensures each vehicle is '
                    'linked to your account only.',
                    style: GoogleFonts.poppins(
                        color: c.textSub, fontSize: 11, height: 1.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  // ══════════════════════════════════════════════════════════════════════════
  // APP BAR
  // ══════════════════════════════════════════════════════════════════════════

  PreferredSizeWidget _buildAppBar(AppColorScheme c) => AppBar(
        backgroundColor: c.card,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new,
              color: c.textPrimary, size: 20),
          onPressed: () => Navigator.maybePop(context),
        ),
        title: Text('My Profile',
            style: GoogleFonts.poppins(
                color: c.textPrimary,
                fontWeight: FontWeight.bold,
                fontSize: 18)),
        actions: [
          if (!_isEditing)
            TextButton.icon(
              onPressed: () => setState(() => _isEditing = true),
              icon: Icon(Icons.edit_outlined, color: c.accent, size: 15),
              label: Text('Edit',
                  style: GoogleFonts.poppins(color: c.accent, fontSize: 13)),
            ),
          if (_isEditing && !_isLoading)
            TextButton(
              onPressed: _saveProfile,
              child: Text('Save',
                  style: GoogleFonts.poppins(
                      color: _statusGreen,
                      fontSize: 13,
                      fontWeight: FontWeight.w600)),
            ),
        ],
      );

  // ══════════════════════════════════════════════════════════════════════════
  // AVATAR CARD
  // ══════════════════════════════════════════════════════════════════════════

  Widget _buildAvatarCard(AppColorScheme c) => Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: c.accent.withOpacity(0.2)),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [c.card, c.accent.withOpacity(0.06)],
          ),
        ),
        child: Row(
          children: [
            // ── Photo circle ──────────────────────────────────────────
            GestureDetector(
              onTap: _isEditing ? _pickPhoto : null,
              child: Stack(
                children: [
                  Container(
                    width: 84, height: 84,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                          colors: [_gradientStart, _gradientEnd]),
                      border: Border.all(
                          color: _accentBlue.withOpacity(0.4), width: 2.5),
                    ),
                    child: ClipOval(
                      child: _isSavingPhoto
                          ? const Center(
                              child: SizedBox(
                                  width: 22, height: 22,
                                  child: CircularProgressIndicator(
                                      color: Colors.white, strokeWidth: 2)))
                          : _photoPath != null
                              ? Image.file(File(_photoPath!),
                                  fit: BoxFit.cover)
                              : Center(
                                  child: Text(_initials(),
                                      style: GoogleFonts.poppins(
                                          color: Colors.white,
                                          fontSize: 28,
                                          fontWeight: FontWeight.bold)),
                                ),
                    ),
                  ),
                  if (_isEditing)
                    Positioned(
                      bottom: 2, right: 2,
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          color: _accentBlue,
                          shape: BoxShape.circle,
                          border: Border.all(color: c.bg, width: 1.5),
                        ),
                        child: const Icon(Icons.camera_alt_rounded,
                            color: Colors.white, size: 11),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 18),

            // ── Name + role + status ──────────────────────────────────
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_isEditing)
                    TextField(
                      controller: _nameCtrl,
                      style: GoogleFonts.poppins(
                          color: c.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.bold),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        hintText: 'Your name *',
                        hintStyle:
                            TextStyle(color: c.textMuted, fontSize: 18),
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    )
                  else
                    Text(
                      _nameCtrl.text.isEmpty
                          ? 'Tap Edit to set up'
                          : _nameCtrl.text,
                      style: GoogleFonts.poppins(
                        color: _nameCtrl.text.isEmpty
                            ? c.textMuted
                            : c.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  const SizedBox(height: 3),
                  Text(_selectedRole,
                      style: GoogleFonts.poppins(
                          color: c.textSub, fontSize: 12)),
                  const SizedBox(height: 8),

                  // Profile-complete badge OR nudge
                  if (_profileComplete)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: _statusGreen.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: _statusGreen.withOpacity(0.3)),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.verified_rounded,
                            color: _statusGreen, size: 11),
                        const SizedBox(width: 4),
                        Text('Profile Active',
                            style: GoogleFonts.poppins(
                                color: _statusGreen,
                                fontSize: 10,
                                fontWeight: FontWeight.w600)),
                      ]),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.orange.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: Colors.orange.withOpacity(0.3)),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.warning_amber_rounded,
                            color: Colors.orange, size: 11),
                        const SizedBox(width: 4),
                        Text('Setup Required',
                            style: GoogleFonts.poppins(
                                color: Colors.orange,
                                fontSize: 10,
                                fontWeight: FontWeight.w600)),
                      ]),
                    ),

                  if (_nviqId.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: c.accent.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: c.accent.withOpacity(0.3)),
                      ),
                      child: Text(_nviqId,
                          style: GoogleFonts.poppins(
                              color: c.accent,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.8)),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );

  // ══════════════════════════════════════════════════════════════════════════
  // VEHICLES CARD
  // ══════════════════════════════════════════════════════════════════════════

  Widget _buildVehiclesCard(AppColorScheme c, FleetProvider fleet) {
    // When profile is not complete, show a locked placeholder
    if (!_profileComplete) {
      return Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: c.border),
        ),
        child: Row(children: [
          Icon(Icons.lock_outline_rounded,
              color: c.textMuted.withOpacity(0.5), size: 22),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              Text('Vehicles locked',
                  style: GoogleFonts.poppins(
                      color: c.textPrimary, fontSize: 14,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 3),
              Text(
                'Complete your profile above to register and view vehicles.',
                style: GoogleFonts.poppins(
                    color: c.textMuted, fontSize: 12),
              ),
            ]),
          ),
        ]),
      );
    }

    final total = fleet.totalVehicles;
    final live  = fleet.liveVehicles;
    final idle  = fleet.idleVehicles;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.accent.withOpacity(0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.directions_car_rounded, color: c.accent, size: 17),
            const SizedBox(width: 8),
            Text('My Vehicles',
                style: GoogleFonts.poppins(
                    color: c.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600)),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: total == 0
                    ? c.border.withOpacity(0.4)
                    : _statusGreen.withOpacity(0.15),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                total == 0 ? 'None yet' : '$total registered',
                style: GoogleFonts.poppins(
                    color: total == 0 ? c.textMuted : _statusGreen,
                    fontSize: 11,
                    fontWeight: FontWeight.w500),
              ),
            ),
          ]),
          if (total > 0) ...[
            const SizedBox(height: 14),
            Row(children: [
              _miniCount(c, 'Live',  '$live',  _statusGreen),
              const SizedBox(width: 8),
              _miniCount(c, 'Idle',  '$idle',  Colors.orange),
              const SizedBox(width: 8),
              _miniCount(c, 'Total', '$total', c.accent),
            ]),
          ] else ...[
            const SizedBox(height: 10),
            Text(
              'Add vehicles from the Dashboard — they will appear here.',
              style: GoogleFonts.poppins(color: c.textMuted, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }

  Widget _miniCount(
      AppColorScheme c, String label, String value, Color color) =>
      Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: c.bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withOpacity(0.2)),
          ),
          child: Column(children: [
            Text(value,
                style: GoogleFonts.poppins(
                    color: color,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
            Text(label,
                style:
                    GoogleFonts.poppins(color: c.textMuted, fontSize: 10)),
          ]),
        ),
      );

  // ══════════════════════════════════════════════════════════════════════════
  // ROLE CARD
  // ══════════════════════════════════════════════════════════════════════════

  Widget _buildRoleCard(AppColorScheme c) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color:
                _isEditing ? c.accent.withOpacity(0.3) : c.border,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.work_outline_rounded,
                  color: c.accent, size: 17),
              const SizedBox(width: 8),
              Text('I am a',
                  style: GoogleFonts.poppins(
                      color: c.textMuted, fontSize: 12)),
            ]),
            const SizedBox(height: 12),
            if (_isEditing)
              Wrap(
                spacing: 8, runSpacing: 8,
                children: _kRoles.map((r) {
                  final selected = _selectedRole == r['label'];
                  return GestureDetector(
                    onTap: () =>
                        setState(() => _selectedRole = r['label']),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: selected
                            ? c.accent.withOpacity(0.15)
                            : c.cardMid,
                        borderRadius: BorderRadius.circular(30),
                        border: Border.all(
                          color: selected ? c.accent : c.border,
                          width: selected ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(r['icon'] as IconData,
                              color: selected
                                  ? c.accent
                                  : c.textMuted,
                              size: 14),
                          const SizedBox(width: 6),
                          Text(r['label'] as String,
                              style: GoogleFonts.poppins(
                                color: selected
                                    ? c.accent
                                    : c.textSub,
                                fontSize: 12,
                                fontWeight: selected
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                              )),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              )
            else
              Row(children: [
                Icon(
                  _kRoles.firstWhere(
                    (r) => r['label'] == _selectedRole,
                    orElse: () => _kRoles[0],
                  )['icon'] as IconData,
                  color: c.accent,
                  size: 15,
                ),
                const SizedBox(width: 8),
                Text(_selectedRole,
                    style: GoogleFonts.poppins(
                        color: c.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w500)),
              ]),
          ],
        ),
      );

  // ══════════════════════════════════════════════════════════════════════════
  // SMALL WIDGETS
  // ══════════════════════════════════════════════════════════════════════════

  Widget _sectionLabel(String title, AppColorScheme c) => Row(children: [
        Container(
          width: 3, height: 16,
          decoration: BoxDecoration(
              color: c.accent, borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(width: 10),
        Text(title,
            style: GoogleFonts.poppins(
                color: c.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600)),
      ]);

  Widget _field({
    required AppColorScheme c,
    required IconData icon,
    required String label,
    required TextEditingController ctrl,
    String hint = '',
    TextInputType keyboard = TextInputType.text,
  }) =>
      Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: _isEditing ? c.accent.withOpacity(0.28) : c.border,
          ),
        ),
        child: Row(children: [
          Icon(icon, color: c.accent, size: 18),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: GoogleFonts.poppins(
                        color: c.textMuted, fontSize: 10)),
                const SizedBox(height: 3),
                if (_isEditing)
                  TextField(
                    controller: ctrl,
                    keyboardType: keyboard,
                    style: GoogleFonts.poppins(
                        color: c.textPrimary, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: hint,
                      hintStyle: TextStyle(color: c.textMuted),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  )
                else
                  Text(
                    ctrl.text.isEmpty ? 'Not set' : ctrl.text,
                    style: GoogleFonts.poppins(
                      color: ctrl.text.isEmpty
                          ? c.textMuted
                          : c.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
              ],
            ),
          ),
          if (_isEditing)
            Icon(Icons.edit, color: c.textMuted, size: 12),
        ]),
      );

  Widget _infoTile({
    required AppColorScheme c,
    required IconData icon,
    required String label,
    required String value,
  }) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.border),
        ),
        child: Row(children: [
          Icon(icon, color: _statusGreen, size: 18),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: GoogleFonts.poppins(
                      color: c.textMuted, fontSize: 10)),
              const SizedBox(height: 3),
              Text(value,
                  style: GoogleFonts.poppins(
                      color: c.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w500)),
            ],
          ),
        ]),
      );

  // ── Action buttons ─────────────────────────────────────────────────────────

  Widget _primaryBtn(String label, VoidCallback? onTap,
      {bool loading = false, required AppColorScheme c}) =>
      SizedBox(
        width: double.infinity,
        height: 52,
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: c.accent,
            foregroundColor: Colors.white,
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
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 14)),
        ),
      );

  Widget _ghostBtn(String label, VoidCallback onTap, AppColorScheme c) =>
      SizedBox(
        width: double.infinity,
        height: 52,
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            side: BorderSide(color: c.border),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16)),
          ),
          onPressed: onTap,
          child: Text(label,
              style: GoogleFonts.poppins(
                  color: c.textSub, fontSize: 14)),
        ),
      );

  Widget _dangerBtn(AppColorScheme c) => SizedBox(
        width: double.infinity,
        height: 52,
        child: OutlinedButton.icon(
          onPressed: () => _showLogoutDialog(c),
          icon: const Icon(Icons.logout_rounded,
              color: Colors.redAccent, size: 17),
          label: Text('Logout',
              style: GoogleFonts.poppins(
                  color: Colors.redAccent,
                  fontWeight: FontWeight.w600,
                  fontSize: 14)),
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: Colors.redAccent),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16)),
          ),
        ),
      );

  // ── Logout dialog ──────────────────────────────────────────────────────────

  void _showLogoutDialog(AppColorScheme c) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.card,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20)),
        title: Row(children: [
          const Icon(Icons.logout_rounded,
              color: Colors.redAccent, size: 22),
          const SizedBox(width: 12),
          Text('Logout?',
              style: GoogleFonts.poppins(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w600)),
        ]),
        content: Text(
          'You will need to log in again to access your fleet.',
          style: GoogleFonts.poppins(color: c.textSub, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Stay',
                style: GoogleFonts.poppins(color: c.textMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              await _logout();
            },
            child: Text('Logout',
                style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }
}