// lib/screens/settings_screen.dart
//
// NVIQ Settings — with fully working Referral System + QR Code Display
//
// pubspec.yaml dependencies needed:
//   share_plus: ^10.0.2       ← native share sheet
//   qr_flutter: ^4.1.0        ← generates the QR image the user shows/shares
//   mobile_scanner: ^5.2.3    ← used in login_screen.dart to scan QR codes

import 'dart:ui' as ui;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io';

import '../providers/app_settings_provider.dart';
import '../services/referral_service.dart';
import '../services/auth_helper.dart';
import 'support_screen.dart';

const String kApkDownloadUrl = 'https://nviq.app/download';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  // ── Referral state ─────────────────────────────────────────────────────────
  String? _referralCode;
  int     _totalReferrals  = 0;
  bool    _referralLoading = true;
  String? _referralError;
  bool    _codeCopied      = false;
  bool    _showQr          = false;       // toggle between code view and QR view
  bool    _sharingQr       = false;       // loading state for share-as-image

  // Key to capture the QR widget as an image for sharing
  final GlobalKey _qrKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _loadReferral();
  }

  Future<void> _loadReferral() async {
    setState(() { _referralLoading = true; _referralError = null; });
    try {
      final data = await ReferralService.getMyReferral();
      if (!mounted) return;
      if (data != null && data['code'] != null) {
        setState(() {
          _referralCode    = data['code'] as String;
          _totalReferrals  = (data['totalReferrals'] as int?) ?? 0;
          _referralLoading = false;
        });
      } else {
        setState(() {
          _referralLoading = false;
          _referralError   = 'Could not load referral code.\nCheck your connection and try again.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() { _referralLoading = false; _referralError = 'Error: $e'; });
    }
  }

  Future<void> _copyCode() async {
    final code = _referralCode;
    if (code == null || code.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    setState(() => _codeCopied = true);
    await Future.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _codeCopied = false);
  }

  // ── Share as text (always works) ───────────────────────────────────────────
  void _shareApp() {
    final code = _referralCode;
    final String shareText;
    if (code != null && code.isNotEmpty) {
      final link = '$kApkDownloadUrl?ref=${Uri.encodeComponent(code)}';
      shareText = '🚀 Manage your fleet smarter with NVIQ Fleet!\n\n'
          'Download using my referral code: $code\n\n'
          '👉 $link\n\n'
          'Enter my code at signup to get started!';
    } else {
      shareText = '🚀 Manage your fleet smarter with NVIQ Fleet!\n\n'
          '👉 $kApkDownloadUrl\n\n'
          'Real-time GPS tracking for your vehicles.';
    }
    Share.share(shareText,
        subject: 'Track your fleet with NVIQ — Download the app');
  }

  // ── Share QR as image ──────────────────────────────────────────────────────
  // Renders the QR widget to a PNG, saves to a temp file, then shares it.
  // The recipient can screenshot it or the sender can share the image directly.
  Future<void> _shareQrImage() async {
    if (_sharingQr) return;
    setState(() => _sharingQr = true);

    try {
      // Capture the RepaintBoundary widget as a PNG
      final boundary = _qrKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) {
        _shareApp(); // fallback to text share
        return;
      }

      final image    = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(
          format: ui.ImageByteFormat.png);
      if (byteData == null) { _shareApp(); return; }

      final bytes = byteData.buffer.asUint8List();

      // Write to temp file
      final dir  = await getTemporaryDirectory();
      final file = File('${dir.path}/nviq_referral_qr.png');
      await file.writeAsBytes(bytes);

      if (!mounted) return;

      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'image/png')],
        text: 'Scan this QR code to join NVIQ Fleet!\n'
            'Or use referral code: ${_referralCode ?? ''}\n\n'
            '👉 $kApkDownloadUrl',
        subject: 'Join NVIQ Fleet — Scan my referral QR',
      );
    } catch (e) {
      debugPrint('QR share error: $e');
      _shareApp(); // fallback
    } finally {
      if (mounted) setState(() => _sharingQr = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppSettingsProvider>();
    final c = AppColors.of(context);

    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.card,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded,
              color: c.textPrimary, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text('Settings',
            style: GoogleFonts.poppins(
                color: c.textPrimary,
                fontWeight: FontWeight.bold,
                fontSize: 18)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SectionHeader(
                title: 'Refer & Share',
                icon: Icons.card_giftcard_rounded,
                c: c),
            _buildReferralCard(c),

            const SizedBox(height: 24),

            _SectionHeader(
                title: 'Appearance', icon: Icons.palette_rounded, c: c),
            _ToggleTile(
              title:    'Dark Mode',
              subtitle: s.darkMode ? 'App is using dark theme' : 'App is using light theme',
              icon:     s.darkMode ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
              color:    s.darkMode ? const Color(0xff7c5ff5) : const Color(0xfff59e0b),
              value:    s.darkMode,
              c:        c,
              onChanged: (v) => context.read<AppSettingsProvider>().setDarkMode(v),
            ),

            const SizedBox(height: 24),

            _SectionHeader(
                title: 'Notifications',
                icon: Icons.notifications_rounded,
                c: c),
            _ToggleTile(
              title: 'Push Notifications', subtitle: 'Receive alerts for critical fleet events',
              icon: Icons.notifications_active_rounded, color: c.accent,
              value: s.pushNotif, c: c,
              onChanged: (v) => context.read<AppSettingsProvider>().setPushNotif(v),
            ),
            _ToggleTile(
              title: 'Sound Alerts', subtitle: 'Play audio when an alert fires',
              icon: Icons.volume_up_rounded, color: const Color(0xff06b6d4),
              value: s.soundAlerts, c: c,
              onChanged: (v) => context.read<AppSettingsProvider>().setSoundAlerts(v),
            ),
            _ToggleTile(
              title: 'Vibration', subtitle: 'Vibrate on incoming alerts',
              icon: Icons.vibration_rounded, color: const Color(0xffa855f7),
              value: s.vibration, c: c,
              onChanged: (v) => context.read<AppSettingsProvider>().setVibration(v),
            ),

            const SizedBox(height: 24),

            _SectionHeader(title: 'Map', icon: Icons.map_rounded, c: c),
            _MapTypeTile(c: c, s: s),

            const SizedBox(height: 24),

            _SectionHeader(
                title: 'Device Info',
                icon: Icons.satellite_alt_rounded,
                c: c),
            _InfoTile(label: 'GPS Protocol', value: 'GT06 / GPRS',      icon: Icons.settings_input_antenna_rounded, color: const Color(0xff10b981), c: c),
            _InfoTile(label: 'Tracker Type', value: '2G GPS Tracker',   icon: Icons.gps_fixed_rounded,              color: c.accent,                c: c),
            _InfoTile(label: 'Update Rate',  value: 'Every 10 seconds', icon: Icons.update_rounded,                 color: const Color(0xffa855f7), c: c),
            _InfoTile(label: 'App Version',  value: '2.1.7',            icon: Icons.info_outline_rounded,           color: c.textMuted,             c: c),

            const SizedBox(height: 24),

            _SectionHeader(
                title: 'Support', icon: Icons.support_agent_rounded, c: c),
            _ActionTile(
              title: 'Contact Support', subtitle: 'Reach our team for help',
              icon: Icons.headset_mic_rounded, color: c.accent, c: c,
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const SupportScreen())),
            ),

            const SizedBox(height: 24),

            _SectionHeader(
                title: 'Account', icon: Icons.account_circle_rounded, c: c),
            _ActionTile(
              title: 'Logout', subtitle: 'Sign out of your account',
              icon: Icons.logout_rounded, color: Colors.redAccent, c: c,
              onTap: () => _showLogoutDialog(context, c),
            ),

            const SizedBox(height: 40),
            Center(
              child: Text('© 2025 NVIQ Fleet Systems',
                  style:
                      GoogleFonts.poppins(color: c.textMuted, fontSize: 11)),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // REFERRAL CARD
  // ═══════════════════════════════════════════════════════════════════════════
  Widget _buildReferralCard(AppColorScheme c) {
    const blue  = Color(0xff3b82f6);
    const green = Color(0xff10b981);
    const red   = Color(0xffef4444);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: blue.withOpacity(0.3), width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [

            // ── Header ────────────────────────────────────────────────────
            Row(children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: blue.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.card_giftcard_rounded,
                    color: blue, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Your Referral Code',
                        style: GoogleFonts.poppins(
                            color: c.textPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 14)),
                    Text(
                      _referralLoading
                          ? 'Loading...'
                          : '$_totalReferrals friend${_totalReferrals == 1 ? '' : 's'} joined so far',
                      style: GoogleFonts.poppins(
                          color: c.textMuted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              if (!_referralLoading && _totalReferrals > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: green.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                        color: green.withOpacity(0.3), width: 1),
                  ),
                  child: Text('🎉 $_totalReferrals',
                      style: GoogleFonts.poppins(
                          color: green,
                          fontSize: 12,
                          fontWeight: FontWeight.w600)),
                ),
            ]),

            const SizedBox(height: 16),

            // ── Loading ───────────────────────────────────────────────────
            if (_referralLoading)
              Container(
                height: 56,
                decoration: BoxDecoration(
                  color: blue.withOpacity(0.06),
                  borderRadius: BorderRadius.circular(14),
                  border:
                      Border.all(color: blue.withOpacity(0.2), width: 1.5),
                ),
                child: const Center(
                  child: SizedBox(
                    width: 20, height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: blue),
                  ),
                ),
              )

            // ── Error ─────────────────────────────────────────────────────
            else if (_referralError != null)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: red.withOpacity(0.07),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: red.withOpacity(0.25), width: 1.5),
                ),
                child: Column(children: [
                  Row(children: [
                    const Icon(Icons.error_outline_rounded,
                        color: red, size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(_referralError!,
                          style: GoogleFonts.poppins(
                              color: red, fontSize: 12, height: 1.5)),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  GestureDetector(
                    onTap: _loadReferral,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: blue.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: blue.withOpacity(0.3), width: 1),
                      ),
                      child: Text('Retry',
                          style: GoogleFonts.poppins(
                              color: blue,
                              fontSize: 12,
                              fontWeight: FontWeight.w600)),
                    ),
                  ),
                ]),
              )

            // ── Code + QR view ────────────────────────────────────────────
            else ...[

              // Toggle: Code ↔ QR
              Row(children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _showQr = false),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: !_showQr
                            ? blue.withOpacity(0.15)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: !_showQr
                              ? blue.withOpacity(0.4)
                              : blue.withOpacity(0.1),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.tag_rounded,
                              color: !_showQr ? blue : c.textMuted,
                              size: 16),
                          const SizedBox(width: 6),
                          Text('Code',
                              style: GoogleFonts.poppins(
                                color: !_showQr ? blue : c.textMuted,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              )),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _showQr = true),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: _showQr
                            ? blue.withOpacity(0.15)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _showQr
                              ? blue.withOpacity(0.4)
                              : blue.withOpacity(0.1),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.qr_code_rounded,
                              color: _showQr ? blue : c.textMuted,
                              size: 16),
                          const SizedBox(width: 6),
                          Text('QR Code',
                              style: GoogleFonts.poppins(
                                color: _showQr ? blue : c.textMuted,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              )),
                        ],
                      ),
                    ),
                  ),
                ),
              ]),

              const SizedBox(height: 14),

              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: _showQr
                    ? _qrView(blue, c)
                    : _codeView(blue, green, c),
              ),
            ],

            const SizedBox(height: 14),

            // ── Share button ──────────────────────────────────────────────
            SizedBox(
              width: double.infinity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xff2563eb), Color(0xff3b82f6)],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: blue.withOpacity(0.3),
                      blurRadius: 12,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    // When QR tab is active, share the QR image; else share text
                    onTap: _showQr && _referralCode != null
                        ? _shareQrImage
                        : _shareApp,
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: _sharingQr
                          ? const Center(
                              child: SizedBox(
                                width: 20, height: 20,
                                child: CircularProgressIndicator(
                                    color: Colors.white, strokeWidth: 2),
                              ),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  _showQr && _referralCode != null
                                      ? Icons.qr_code_rounded
                                      : Icons.share_rounded,
                                  color: Colors.white, size: 20),
                                const SizedBox(width: 10),
                                Text(
                                  _showQr && _referralCode != null
                                      ? 'Share QR Image'
                                      : 'Share NVIQ App',
                                  style: GoogleFonts.poppins(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 10),
            Center(
              child: Text(
                _showQr
                    ? 'Friend scans this QR on the login screen'
                    : 'Share your code • friends enter it on signup',
                style:
                    GoogleFonts.poppins(color: c.textMuted, fontSize: 11),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Text code view ─────────────────────────────────────────────────────────
  Widget _codeView(Color blue, Color green, AppColorScheme c) {
    return Container(
      key: const ValueKey('code'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: blue.withOpacity(0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: blue.withOpacity(0.25), width: 1.5),
      ),
      child: Row(children: [
        Expanded(
          child: Text(
            _referralCode ?? '',
            style: GoogleFonts.sourceCodePro(
              color: blue,
              fontSize: 24,
              fontWeight: FontWeight.bold,
              letterSpacing: 3,
            ),
          ),
        ),
        GestureDetector(
          onTap: _copyCode,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: _codeCopied
                  ? green.withOpacity(0.15)
                  : blue.withOpacity(0.1),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _codeCopied
                    ? green.withOpacity(0.4)
                    : blue.withOpacity(0.2),
              ),
            ),
            child: Icon(
              _codeCopied ? Icons.check_rounded : Icons.copy_rounded,
              color: _codeCopied ? green : blue,
              size: 18,
            ),
          ),
        ),
      ]),
    );
  }

  // ── QR code view ───────────────────────────────────────────────────────────
  // The QR encodes a URL like: https://nviq.app/download?ref=NVIQ-XXXX
  // When the new user taps "Have a referral code?" → scan QR on the login screen,
  // the scanner reads this URL and extracts the `ref` query param automatically.
  Widget _qrView(Color blue, AppColorScheme c) {
    final code = _referralCode ?? '';
    final qrData = '$kApkDownloadUrl?ref=${Uri.encodeComponent(code)}';

    return Container(
      key: const ValueKey('qr'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: blue.withOpacity(0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: blue.withOpacity(0.2), width: 1.5),
      ),
      child: Column(children: [
        // The RepaintBoundary lets us capture this area as a PNG for sharing
        RepaintBoundary(
          key: _qrKey,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,                  // QR needs white background
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(children: [
              QrImageView(
                data: qrData,
                version: QrVersions.auto,
                size: 180,
                backgroundColor: Colors.white,
                eyeStyle: const QrEyeStyle(
                  eyeShape: QrEyeShape.square,
                  color: Color(0xff1e3a5f),
                ),
                dataModuleStyle: const QrDataModuleStyle(
                  dataModuleShape: QrDataModuleShape.square,
                  color: Color(0xff1e3a5f),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                code,
                style: GoogleFonts.sourceCodePro(
                  color: const Color(0xff1e3a5f),
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'nviq.app',
                style: GoogleFonts.poppins(
                  color: const Color(0xff64748b),
                  fontSize: 11,
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.qr_code_scanner_rounded,
                color: blue.withOpacity(0.6), size: 14),
            const SizedBox(width: 6),
            Text(
              'Friend scans this on the login screen',
              style: GoogleFonts.poppins(
                  color: c.textMuted, fontSize: 11),
            ),
          ],
        ),
      ]),
    );
  }

  void _showLogoutDialog(BuildContext context, AppColorScheme c) {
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
              await AuthHelper.logout(context);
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

// ─────────────────────────────────────────────────────────────────────────────
// SECTION HEADER
// ─────────────────────────────────────────────────────────────────────────────
class _SectionHeader extends StatelessWidget {
  final String title;
  final IconData icon;
  final AppColorScheme c;
  const _SectionHeader(
      {required this.title, required this.icon, required this.c});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(children: [
        Container(
          width: 3, height: 18,
          decoration: BoxDecoration(
              color: c.accent, borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(width: 10),
        Icon(icon, color: c.accent, size: 16),
        const SizedBox(width: 8),
        Text(
          title.toUpperCase(),
          style: GoogleFonts.poppins(
            color: c.accent,
            fontSize: 11,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.2,
          ),
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// TOGGLE TILE
// ─────────────────────────────────────────────────────────────────────────────
class _ToggleTile extends StatelessWidget {
  final String   title, subtitle;
  final IconData icon;
  final Color    color;
  final bool     value;
  final AppColorScheme c;
  final ValueChanged<bool> onChanged;
  const _ToggleTile({
    required this.title, required this.subtitle, required this.icon,
    required this.color, required this.value, required this.c,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
            color: value ? color.withOpacity(0.3) : c.border),
      ),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: color.withOpacity(0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: color, size: 20),
        ),
        const SizedBox(width: 14),
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: GoogleFonts.poppins(
                color: c.textPrimary,
                fontWeight: FontWeight.w600, fontSize: 14)),
            Text(subtitle, style: GoogleFonts.poppins(
                color: c.textMuted, fontSize: 11)),
          ],
        )),
        Switch(
          value: value, onChanged: onChanged,
          activeColor: color, activeTrackColor: color.withOpacity(0.25),
          inactiveTrackColor: c.border, inactiveThumbColor: c.textMuted,
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// MAP TYPE TILE
// ─────────────────────────────────────────────────────────────────────────────
class _MapTypeTile extends StatelessWidget {
  final AppColorScheme c;
  final AppSettingsProvider s;
  const _MapTypeTile({required this.c, required this.s});

  static const _opts = [
    {'value': 'normal',    'label': 'Normal',    'icon': Icons.map_rounded},
    {'value': 'satellite', 'label': 'Satellite', 'icon': Icons.satellite_rounded},
    {'value': 'hybrid',    'label': 'Hybrid',    'icon': Icons.layers_rounded},
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.card, borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.accent.withOpacity(0.25)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: c.accent.withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.map_rounded, color: c.accent, size: 20),
          ),
          const SizedBox(width: 14),
          Text('Map Style', style: GoogleFonts.poppins(
              color: c.textPrimary, fontWeight: FontWeight.w600, fontSize: 14)),
        ]),
        const SizedBox(height: 14),
        Row(children: _opts.map((opt) {
          final sel = s.mapType == opt['value'];
          return Expanded(
            child: GestureDetector(
              onTap: () => context.read<AppSettingsProvider>()
                  .setMapType(opt['value'] as String),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: sel ? c.accent.withOpacity(0.15) : c.cardMid,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: sel ? c.accent : c.border,
                      width: sel ? 1.5 : 1.0),
                ),
                child: Column(children: [
                  Icon(opt['icon'] as IconData,
                      color: sel ? c.accent : c.textMuted, size: 18),
                  const SizedBox(height: 4),
                  Text(opt['label'] as String,
                      style: GoogleFonts.poppins(
                          color: sel ? c.accent : c.textMuted,
                          fontSize: 10, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          );
        }).toList()),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// INFO TILE
// ─────────────────────────────────────────────────────────────────────────────
class _InfoTile extends StatelessWidget {
  final String label, value;
  final IconData icon;
  final Color color;
  final AppColorScheme c;
  const _InfoTile({
    required this.label, required this.value,
    required this.icon, required this.color, required this.c,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
          color: c.card, borderRadius: BorderRadius.circular(18),
          border: Border.all(color: c.border)),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
              color: color.withOpacity(0.10),
              borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, color: color, size: 20),
        ),
        const SizedBox(width: 14),
        Expanded(child: Text(label,
            style: GoogleFonts.poppins(color: c.textSub, fontSize: 14))),
        Text(value, style: GoogleFonts.poppins(
            color: c.textPrimary,
            fontWeight: FontWeight.w600, fontSize: 13)),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// ACTION TILE
// ─────────────────────────────────────────────────────────────────────────────
class _ActionTile extends StatelessWidget {
  final String   title, subtitle;
  final IconData icon;
  final Color    color;
  final AppColorScheme c;
  final VoidCallback onTap;
  const _ActionTile({
    required this.title, required this.subtitle, required this.icon,
    required this.color, required this.c, required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
            color: c.card, borderRadius: BorderRadius.circular(18),
            border: Border.all(color: c.border)),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
                color: color.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: GoogleFonts.poppins(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w600, fontSize: 14)),
              Text(subtitle, style: GoogleFonts.poppins(
                  color: c.textMuted, fontSize: 11)),
            ],
          )),
          Icon(Icons.chevron_right_rounded, color: c.textMuted, size: 22),
        ]),
      ),
    );
  }
}