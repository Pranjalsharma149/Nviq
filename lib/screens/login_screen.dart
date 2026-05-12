// lib/screens/login_screen.dart
//
// NVIQ Fleet — Login Screen
//
// ✅ Changes:
//   1. Daily-session auto-login — if user logged in within the last 24 hours,
//      skip the login screen entirely and go straight to /home.
//   2. Referral code field is COLLAPSED BY DEFAULT — user taps "Have a referral
//      code?" to expand it. Inside, they can type a code OR tap the QR icon to
//      scan a QR code that contains the referral code.
//   3. Complete referral flow: validate → save locally → apply after OTP verify.
//   4. Share link works with or without a code (falls back to plain URL).
//   5. testMode = false — uses real Firebase Phone Auth (free demo tier).
//   6. Token null-check — navigates to /home ONLY after token is confirmed.

import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../services/firebase_service.dart';
import '../services/api_service.dart';
import '../services/referral_service.dart';
import '../config/server_config.dart';

// ─────────────────────────────────────────────────────────────────────────────
// UPDATE THIS to your real APK / Play Store URL:
// ─────────────────────────────────────────────────────────────────────────────
const String kApkDownloadUrl = 'https://nviq.app/download';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with TickerProviderStateMixin {

  // ── Colors ─────────────────────────────────────────────────────────────────
  static const _bg    = Color(0xff08080c);
  static const _card  = Color(0xff111827);
  static const _blue  = Color(0xff3b82f6);
  static const _blue2 = Color(0xff2563eb);
  static const _glow  = Color(0xff1d4ed8);
  static const _green = Color(0xff10b981);

  // ── SharedPrefs Keys ────────────────────────────────────────────────────────
  static const _kPendingReferral = 'pending_referral_code';
  static const _kLastLoginTs     = 'last_login_timestamp_ms';
  static const _kAuthToken       = 'auth_token';

  // 24 hours in milliseconds
  static const _kSessionDuration = 24 * 60 * 60 * 1000;

  // ── Controllers ────────────────────────────────────────────────────────────
  final _phoneCtrl    = TextEditingController();
  final _referralCtrl = TextEditingController();
  final List<TextEditingController> _otpBoxes =
      List.generate(6, (_) => TextEditingController());
  final List<FocusNode> _otpFoci = List.generate(6, (_) => FocusNode());

  // ── State ──────────────────────────────────────────────────────────────────
  bool    _checkingSession  = true;
  bool    _otpSent          = false;
  bool    _loading          = false;

  bool    _showReferral     = false;
  bool    _referralValid    = false;
  bool    _referralChecking = false;
  String  _referralHint     = '';

  String  _verId            = '';
  String? _error;
  String  _loadingMsg       = '';
  int     _resendTimer      = 0;
  Timer?  _timer;
  Timer?  _referralDebounce;

  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);

    _preWarmServer();
    _checkDailySession();
  }

  @override
  void dispose() {
    _pulse.dispose();
    _timer?.cancel();
    _referralDebounce?.cancel();
    _phoneCtrl.dispose();
    _referralCtrl.dispose();
    for (final c in _otpBoxes) c.dispose();
    for (final f in _otpFoci) f.dispose();
    super.dispose();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // DAILY SESSION AUTO-LOGIN
  // ══════════════════════════════════════════════════════════════════════════
  Future<void> _checkDailySession() async {
    try {
      final prefs     = await SharedPreferences.getInstance();
      final token     = prefs.getString(_kAuthToken) ?? '';
      final lastLogin = prefs.getInt(_kLastLoginTs)  ?? 0;
      final now       = DateTime.now().millisecondsSinceEpoch;
      final age       = now - lastLogin;

      if (token.isNotEmpty && age < _kSessionDuration) {
        await ApiService.saveToken(token);
        if (mounted) {
          Navigator.pushReplacementNamed(context, '/home');
          return;
        }
      }
    } catch (_) {}

    if (mounted) {
      setState(() => _checkingSession = false);
      _loadPendingReferral();
    }
  }

  Future<void> _persistSession(String token) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kAuthToken, token);
      await prefs.setInt(_kLastLoginTs,
          DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
  }

  // ── Pre-fill referral from deep-link / saved prefs ────────────────────────
  Future<void> _loadPendingReferral() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_kPendingReferral) ?? '';
      if (saved.isNotEmpty && mounted) {
        _referralCtrl.text = saved;
        setState(() => _showReferral = true);
        _validateReferralCode(saved);
      }
    } catch (_) {}
  }

  // ── Debounced referral validation ─────────────────────────────────────────
  void _onReferralChanged(String value) {
    setState(() {
      _referralValid = false;
      _referralHint  = '';
    });
    _referralDebounce?.cancel();
    if (value.trim().length < 4) return;
    _referralDebounce = Timer(const Duration(milliseconds: 700), () {
      _validateReferralCode(value.trim());
    });
  }

  Future<void> _validateReferralCode(String code) async {
    if (code.isEmpty) return;
    setState(() => _referralChecking = true);
    final result = await ReferralService.validateCode(code);
    if (!mounted) return;
    setState(() {
      _referralChecking = false;
      _referralValid    = result['valid'] == true;
      _referralHint     = _referralValid
          ? 'Referred by ${result['referrerName'] ?? 'a friend'} 👋'
          : (result['valid'] == false ? 'Invalid referral code' : '');
    });
  }

  // ── QR Code Scanner ────────────────────────────────────────────────────────
  Future<void> _openQrScanner() async {
    final result = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const _QrScannerScreen(),
      ),
    );
    if (result == null || !mounted) return;

    String code = result.trim();
    try {
      final uri = Uri.parse(result);
      final ref = uri.queryParameters['ref'];
      if (ref != null && ref.isNotEmpty) code = ref;
    } catch (_) {}

    if (code.isNotEmpty) {
      _referralCtrl.text = code;
      setState(() {
        _showReferral  = true;
        _referralValid = false;
        _referralHint  = '';
      });
      _validateReferralCode(code);
    }
  }

  // ── OTP helpers ────────────────────────────────────────────────────────────
  String get _otp => _otpBoxes.map((c) => c.text).join();
  void _err(String? m) => setState(() => _error = m);
  void _clearError()   => setState(() => _error = null);

  void _startResendTimer() {
    _resendTimer = 30;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) { t.cancel(); return; }
      setState(() { if (--_resendTimer <= 0) t.cancel(); });
    });
  }

  // ── Server helpers ─────────────────────────────────────────────────────────
  Future<void> _preWarmServer() async {
    try {
      await http.get(
        Uri.parse('${ServerConfig.serverUrl}/api/health'),
        headers: {'ngrok-skip-browser-warning': 'true'},
      ).timeout(const Duration(seconds: 40));
    } catch (_) {}
  }

  Future<void> _ensureServerAwake() async {
    if (mounted) setState(() { _loading = true; _loadingMsg = 'Preparing…'; });
    try {
      await http.get(
        Uri.parse('${ServerConfig.serverUrl}/api/health'),
        headers: {'ngrok-skip-browser-warning': 'true'},
      ).timeout(const Duration(seconds: 40));
    } catch (_) {}
    if (mounted) setState(() => _loadingMsg = '');
  }

  // ── Fetch JWT from backend after Firebase OTP succeeds ────────────────────
  // Uses /api/auth/phone-login — no paid Firebase tier needed.
  // Firebase free demo tier handles OTP; backend just creates/finds the user.
  Future<String?> _fetchToken({
    required String phone,
    required String name,
    required String firebaseUid,
  }) async {
    try {
      if (mounted) setState(() => _loadingMsg = 'Authenticating…');

      final response = await http.post(
        Uri.parse('${ServerConfig.serverUrl}/api/auth/phone-login'),
        headers: {
          'Content-Type':               'application/json',
          'ngrok-skip-browser-warning': 'true',
        },
        body: jsonEncode({
          'phone':       phone,
          'name':        name,
          'firebaseUid': firebaseUid,
        }),
      ).timeout(const Duration(seconds: 30));

      debugPrint('phone-login status: ${response.statusCode}');
      debugPrint('phone-login body:   ${response.body}');

      final data = jsonDecode(response.body) as Map<String, dynamic>;

      if (data['success'] == true && data['token'] != null) {
        final token = data['token'] as String;
        await ApiService.saveToken(token);
        await _persistSession(token);
        return token;
      }

      // Surface the server error message in the UI
      final serverMsg = data['message'] as String? ?? 'Login failed';
      _err('Login failed — $serverMsg');
      return null;
    } catch (e) {
      debugPrint('_fetchToken error: $e');
      _err('Could not reach server. Check your connection.');
      return null;
    } finally {
      if (mounted) setState(() => _loadingMsg = '');
    }
  }

  // ── Send OTP (Firebase free demo tier) ────────────────────────────────────
  Future<void> _sendOtp() async {
    final raw = _phoneCtrl.text.trim();
    if (raw.isEmpty)     { _err('Enter your phone number'); return; }
    if (raw.length < 10) { _err('Enter a valid 10-digit number'); return; }

    final refCode = _referralCtrl.text.trim();
    if (refCode.isNotEmpty) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kPendingReferral, refCode);
    }

    _clearError();
    final phone = raw.startsWith('+') ? raw : '+91$raw';

    setState(() => _loading = true);
    await _ensureServerAwake();

    // Firebase free demo tier: real SMS OTP is sent at no cost
    // up to the daily quota. No Blaze plan required.
    await FirebaseService().sendPhoneOtp(
      phoneNumber: phone,
      onCodeSent: (vid) {
        if (!mounted) return;
        setState(() {
          _verId   = vid;
          _otpSent = true;
          _loading = false;
        });
        _startResendTimer();
        Future.delayed(
          const Duration(milliseconds: 100),
          () { if (mounted) _otpFoci[0].requestFocus(); },
        );
      },
      onError: (e) {
        if (!mounted) return;
        setState(() { _loading = false; _error = e; });
      },
    );
  }

  // ── Verify OTP ─────────────────────────────────────────────────────────────
  Future<void> _verifyOtp() async {
    if (_otp.length < 6) { _err('Enter all 6 digits'); return; }

    _clearError();
    setState(() => _loading = true);

    try {
      final rawPhone = _phoneCtrl.text.trim();
      final phone    = rawPhone.startsWith('+') ? rawPhone : '+91$rawPhone';

      if (mounted) setState(() => _loadingMsg = 'Verifying…');

      final user = await FirebaseService().verifyOtpAndLogin(
        verificationId: _verId,
        otp: _otp,
        phoneNumber: phone,
      );

      if (!mounted) return;

      if (user == null) {
        _err('Verification failed. Check the code and try again.');
        return;
      }

      // ── Get backend JWT ──────────────────────────────────────────────────
      final token = await _fetchToken(
        phone:       phone,
        name:        (user['displayName'] as String?) ?? 'User',
        firebaseUid: (user['uid'] as String?) ?? '',
      );

      if (!mounted) return;

      // Only navigate if we actually got a token
      if (token == null) return; // _fetchToken already set _error

      await _applyPendingReferral(phone);

      if (!mounted) return;
      HapticFeedback.heavyImpact();
      Navigator.pushReplacementNamed(context, '/home');

    } catch (e) {
      final errMsg = e.toString().replaceAll('Exception:', '').trim();
      _err(errMsg.isEmpty ? 'Something went wrong. Please try again.' : errMsg);
    } finally {
      if (mounted) setState(() { _loading = false; _loadingMsg = ''; });
    }
  }

  // ── Apply pending referral after login ─────────────────────────────────────
  Future<void> _applyPendingReferral(String phone) async {
    try {
      final prefs   = await SharedPreferences.getInstance();
      final refCode = prefs.getString(_kPendingReferral) ?? '';
      if (refCode.isEmpty) return;
      final ok = await ReferralService.applyReferralCode(refCode, phone);
      if (ok) {
        await prefs.remove(_kPendingReferral);
        debugPrint('✅ Referral code $refCode applied successfully');
      }
    } catch (e) {
      debugPrint('applyPendingReferral error: $e');
    }
  }

  // ── Edit / Resend helpers ──────────────────────────────────────────────────
  void _editPhoneNumber() {
    for (final c in _otpBoxes) c.clear();
    setState(() { _otpSent = false; _error = null; _resendTimer = 0; });
  }

  void _resendOtp() {
    for (final c in _otpBoxes) c.clear();
    setState(() => _error = null);
    _sendOtp();
  }

  // ── Share app link ──────────────────────────────────────────────────────────
  void _shareApp() {
    final code = _referralCtrl.text.trim();
    final String shareText;
    if (code.isNotEmpty) {
      final link = '$kApkDownloadUrl?ref=${Uri.encodeComponent(code)}';
      shareText  = '🚀 Manage your fleet smarter with NVIQ Fleet!\n\n'
          'Download the app using my referral code: $code\n\n'
          '👉 $link\n\n'
          'Use my code at signup to get started!';
    } else {
      shareText = '🚀 Manage your fleet smarter with NVIQ Fleet!\n\n'
          '👉 $kApkDownloadUrl\n\n'
          'Real-time GPS tracking for your vehicles.';
    }
    Share.share(shareText,
        subject: 'Track your fleet with NVIQ — Download the app');
  }

  // ══════════════════════════════════════════════════════════════════════════
  // BUILD
  // ══════════════════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    if (_checkingSession) return _splashLoader();

    return Scaffold(
      backgroundColor: _bg,
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          _background(),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const SizedBox(height: 48),
                  _logoSection(),
                  const SizedBox(height: 56),
                  _headingSection(),
                  const SizedBox(height: 48),

                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 400),
                    transitionBuilder: (child, anim) => SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0.1, 0),
                        end:   Offset.zero,
                      ).animate(CurvedAnimation(
                          parent: anim, curve: Curves.easeOut)),
                      child: FadeTransition(opacity: anim, child: child),
                    ),
                    child: _otpSent
                        ? _otpInputSection()
                        : _phoneInputSection(),
                  ),

                  if (!_otpSent) ...[
                    const SizedBox(height: 20),
                    _referralToggleRow(),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOut,
                      child: _showReferral
                          ? Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: _referralInputField(),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],

                  if (_error != null) ...[
                    const SizedBox(height: 20),
                    _errorWidget(),
                  ],

                  const SizedBox(height: 28),
                  _primaryButton(),

                  if (_otpSent) ...[
                    const SizedBox(height: 20),
                    _resendSection(),
                    const SizedBox(height: 16),
                    _changeNumberButton(),
                  ],

                  const SizedBox(height: 40),
                  _shareAppButton(),
                  const SizedBox(height: 48),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Splash ─────────────────────────────────────────────────────────────────
  Widget _splashLoader() => Scaffold(
    backgroundColor: _bg,
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 80, height: 80,
            decoration: BoxDecoration(
              color: _blue.withOpacity(0.08),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                  color: _blue.withOpacity(0.15), width: 1.5),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child:
                  Image.asset('assets/images/nviq.png', fit: BoxFit.contain),
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: 20, height: 20,
            child: CircularProgressIndicator(
                color: _blue.withOpacity(0.6), strokeWidth: 2),
          ),
        ],
      ),
    ),
  );

  // ── WIDGETS ────────────────────────────────────────────────────────────────

  Widget _background() => AnimatedBuilder(
    animation: _pulse,
    builder: (_, __) => Container(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(
              -0.3 + _pulse.value * 0.2, -0.9 + _pulse.value * 0.1),
          radius: 1.1,
          colors: [
            _glow.withOpacity(0.15),
            _blue.withOpacity(0.05),
            _bg.withOpacity(0),
          ],
        ),
      ),
    ),
  );

  Widget _logoSection() => Column(
    children: [
      Container(
        width: 100, height: 100,
        decoration: BoxDecoration(
          color: _blue.withOpacity(0.08),
          borderRadius: BorderRadius.circular(28),
          border:
              Border.all(color: _blue.withOpacity(0.15), width: 1.5),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child:
              Image.asset('assets/images/nviq.png', fit: BoxFit.contain),
        ),
      )
          .animate()
          .fadeIn(duration: 600.ms)
          .scale(
            begin: const Offset(0.85, 0.85),
            end:   const Offset(1.0, 1.0),
            duration: 700.ms,
            curve: Curves.easeOut,
          ),
    ],
  );

  Widget _headingSection() => Column(
    children: [
      Text(
        _otpSent ? 'Verify OTP' : 'Welcome to NVIQ',
        style: GoogleFonts.poppins(
          color: Colors.white, fontSize: 32,
          fontWeight: FontWeight.w700, height: 1.2,
        ),
        textAlign: TextAlign.center,
      ).animate().fadeIn(duration: 500.ms),
      const SizedBox(height: 12),
      Text(
        _otpSent
            ? 'Enter the 6-digit code sent to your phone'
            : 'Sign in to manage your fleet',
        style: GoogleFonts.poppins(
          color: Colors.white.withOpacity(0.6),
          fontSize: 14, height: 1.5, fontWeight: FontWeight.w400,
        ),
        textAlign: TextAlign.center,
      ).animate().fadeIn(duration: 500.ms, delay: 100.ms),
    ],
  );

  Widget _phoneInputSection() => Column(
    key: const ValueKey('phone-input'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Container(
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: Colors.white.withOpacity(0.08), width: 1),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.2),
                blurRadius: 12,
                offset: const Offset(0, 4)),
          ],
        ),
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: 16, vertical: 16),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('🇮🇳', style: TextStyle(fontSize: 22)),
                  const SizedBox(width: 10),
                  Text('+91',
                      style: GoogleFonts.poppins(
                          color: Colors.white.withOpacity(0.7),
                          fontSize: 16,
                          fontWeight: FontWeight.w500)),
                ],
              ),
            ),
            Container(
                width: 1,
                height: 24,
                color: Colors.white.withOpacity(0.1)),
            Expanded(
              child: TextField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                autofocus: true,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 1),
                decoration: InputDecoration(
                  hintText: '9876543210',
                  hintStyle: GoogleFonts.poppins(
                      color: Colors.white.withOpacity(0.3),
                      fontSize: 16),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 16),
                ),
                onSubmitted: (_) => _sendOtp(),
              ),
            ),
          ],
        ),
      ).animate().fadeIn(duration: 400.ms),
    ],
  );

  Widget _referralToggleRow() => GestureDetector(
    onTap: () => setState(() => _showReferral = !_showReferral),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.card_giftcard_rounded,
            color: _blue.withOpacity(0.7), size: 16),
        const SizedBox(width: 6),
        Text(
          _showReferral ? 'Hide referral code' : 'Have a referral code?',
          style: GoogleFonts.poppins(
            color: _blue.withOpacity(0.8),
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(width: 4),
        Icon(
          _showReferral
              ? Icons.expand_less_rounded
              : Icons.expand_more_rounded,
          color: _blue.withOpacity(0.7),
          size: 16,
        ),
      ],
    ),
  );

  Widget _referralInputField() {
    final borderColor = _referralValid
        ? _green
        : (_referralHint.isNotEmpty && !_referralValid)
            ? Colors.redAccent
            : Colors.white.withOpacity(0.12);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          decoration: BoxDecoration(
            color: _card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor, width: 1.5),
          ),
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: _referralChecking
                    ? SizedBox(
                        width: 16, height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: _blue.withOpacity(0.7)),
                      )
                    : Icon(
                        _referralValid
                            ? Icons.check_circle_rounded
                            : Icons.card_giftcard_rounded,
                        color: _referralValid
                            ? _green
                            : Colors.white.withOpacity(0.4),
                        size: 20,
                      ),
              ),
              Expanded(
                child: TextField(
                  controller: _referralCtrl,
                  textCapitalization: TextCapitalization.characters,
                  style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 1.5,
                  ),
                  decoration: InputDecoration(
                    hintText: 'NVIQ-XXXX or scan QR',
                    hintStyle: GoogleFonts.poppins(
                        color: Colors.white.withOpacity(0.25),
                        fontSize: 14),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 0, vertical: 14),
                  ),
                  onChanged: _onReferralChanged,
                ),
              ),
              GestureDetector(
                onTap: _openQrScanner,
                child: Container(
                  margin: const EdgeInsets.only(right: 10),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _blue.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: _blue.withOpacity(0.3), width: 1),
                  ),
                  child: Icon(Icons.qr_code_scanner_rounded,
                      color: _blue, size: 20),
                ),
              ),
            ],
          ),
        ),
        if (_referralHint.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text(
              _referralHint,
              style: GoogleFonts.poppins(
                color: _referralValid ? _green : Colors.redAccent,
                fontSize: 12,
              ),
            ),
          ),
      ],
    );
  }

  Widget _otpInputSection() => Column(
    key: const ValueKey('otp-input'),
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: List.generate(6, _otpBox),
      ).animate().fadeIn(duration: 400.ms),
    ],
  );

  Widget _otpBox(int index) {
    final isFocused = _otpFoci[index].hasFocus;
    final isFilled  = _otpBoxes[index].text.isNotEmpty;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: 50, height: 60,
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isFocused
              ? _blue
              : isFilled
                  ? _blue.withOpacity(0.4)
                  : Colors.white.withOpacity(0.1),
          width: isFocused ? 2 : 1.5,
        ),
        boxShadow: isFocused
            ? [
                BoxShadow(
                    color: _blue.withOpacity(0.2),
                    blurRadius: 12,
                    offset: const Offset(0, 4))
              ]
            : null,
      ),
      child: TextField(
        controller: _otpBoxes[index],
        focusNode: _otpFoci[index],
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        maxLength: 1,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        style: GoogleFonts.poppins(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.w600),
        decoration: const InputDecoration(
            counterText: '',
            border: InputBorder.none,
            contentPadding: EdgeInsets.zero),
        onChanged: (value) {
          setState(() {});
          if (value.isNotEmpty) {
            if (index < 5) {
              _otpFoci[index + 1].requestFocus();
            } else if (_otp.length == 6 && !_loading) {
              _otpFoci[index].unfocus();
            }
          } else if (value.isEmpty && index > 0) {
            _otpFoci[index - 1].requestFocus();
          }
        },
      ),
    );
  }

  Widget _errorWidget() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: const Color(0xffef4444).withOpacity(0.1),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
          color: const Color(0xffef4444).withOpacity(0.3), width: 1),
    ),
    child: Row(
      children: [
        const Icon(Icons.error_outline_rounded,
            color: Color(0xffef4444), size: 18),
        const SizedBox(width: 12),
        Expanded(
          child: Text(_error!,
              style: GoogleFonts.poppins(
                  color: const Color(0xffef4444),
                  fontSize: 13,
                  height: 1.4)),
        ),
      ],
    ),
  )
      .animate()
      .fadeIn(duration: 200.ms)
      .shake(hz: 3, offset: const Offset(2, 0));

  Widget _primaryButton() => SizedBox(
    width: double.infinity, height: 56,
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: _loading
            ? LinearGradient(colors: [
                _blue.withOpacity(0.3),
                _blue2.withOpacity(0.3)
              ])
            : const LinearGradient(
                colors: [Color(0xff2563eb), Color(0xff3b82f6)],
                begin: Alignment.centerLeft,
                end:   Alignment.centerRight,
              ),
        borderRadius: BorderRadius.circular(14),
        boxShadow: _loading
            ? []
            : [
                BoxShadow(
                    color: _blue.withOpacity(0.3),
                    blurRadius: 16,
                    offset: const Offset(0, 6))
              ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _loading ? null : (_otpSent ? _verifyOtp : _sendOtp),
          borderRadius: BorderRadius.circular(14),
          child: Center(
            child: _loading
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const SizedBox(
                          width: 20, height: 20,
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2)),
                      if (_loadingMsg.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(_loadingMsg,
                            style: GoogleFonts.poppins(
                                color: Colors.white.withOpacity(0.7),
                                fontSize: 10)),
                      ],
                    ],
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        _otpSent ? 'Verify OTP' : 'Send OTP',
                        style: GoogleFonts.poppins(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(width: 10),
                      Icon(
                        _otpSent
                            ? Icons.check_rounded
                            : Icons.arrow_forward_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                    ],
                  ),
          ),
        ),
      ),
    ),
  );

  Widget _resendSection() => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Text("Didn't receive code? ",
          style: GoogleFonts.poppins(
              color: Colors.white.withOpacity(0.6), fontSize: 13)),
      if (_resendTimer > 0)
        Container(
          padding:
              const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.05),
              borderRadius: BorderRadius.circular(20)),
          child: Text('${_resendTimer}s',
              style: GoogleFonts.poppins(
                  color: Colors.white.withOpacity(0.5),
                  fontSize: 12,
                  fontWeight: FontWeight.w500)),
        )
      else
        GestureDetector(
          onTap: _resendOtp,
          child: Text('Resend',
              style: GoogleFonts.poppins(
                  color: _blue,
                  fontSize: 13,
                  fontWeight: FontWeight.w600)),
        ),
    ],
  );

  Widget _changeNumberButton() => TextButton(
    onPressed: _editPhoneNumber,
    style: TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(vertical: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
            color: Colors.white.withOpacity(0.1), width: 1),
      ),
    ),
    child: Text('Change Number',
        style: GoogleFonts.poppins(
            color: Colors.white.withOpacity(0.6),
            fontSize: 13,
            fontWeight: FontWeight.w500)),
  );

  Widget _shareAppButton() => Column(
    children: [
      Text(
        'Know someone with a fleet?',
        style: GoogleFonts.poppins(
            color: Colors.white.withOpacity(0.35), fontSize: 12),
      ),
      const SizedBox(height: 10),
      SizedBox(
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.05),
            borderRadius: BorderRadius.circular(14),
            border:
                Border.all(color: _blue.withOpacity(0.25), width: 1.5),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: _shareApp,
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.share_rounded,
                        color: _blue.withOpacity(0.8), size: 18),
                    const SizedBox(width: 8),
                    Text(
                      'Share NVIQ App',
                      style: GoogleFonts.poppins(
                        color: _blue.withOpacity(0.9),
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

// ══════════════════════════════════════════════════════════════════════════════
// QR SCANNER SCREEN
// ══════════════════════════════════════════════════════════════════════════════
class _QrScannerScreen extends StatefulWidget {
  const _QrScannerScreen();
  @override
  State<_QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<_QrScannerScreen> {
  static const _bg   = Color(0xff08080c);
  static const _blue = Color(0xff3b82f6);

  final MobileScannerController _ctrl = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    returnImage: false,
  );
  bool _scanned = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_scanned) return;
    final code = capture.barcodes.firstOrNull?.rawValue;
    if (code != null && code.isNotEmpty) {
      _scanned = true;
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop(code);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Scan Referral QR',
          style: GoogleFonts.poppins(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.flash_on_rounded,
                color: Colors.white70),
            onPressed: () => _ctrl.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        alignment: Alignment.center,
        children: [
          MobileScanner(controller: _ctrl, onDetect: _onDetect),
          _ScanOverlay(),
          Positioned(
            bottom: 60,
            child: Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: 20, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.6),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color: _blue.withOpacity(0.3), width: 1),
              ),
              child: Text(
                'Point camera at the referral QR code',
                style: GoogleFonts.poppins(
                    color: Colors.white.withOpacity(0.8),
                    fontSize: 13),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScanOverlay extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    const cutSize = 260.0;
    const corner  = 20.0;
    const stroke  = 3.0;
    const clr     = Color(0xff3b82f6);

    return Stack(
      alignment: Alignment.center,
      children: [
        ColorFiltered(
          colorFilter: const ColorFilter.mode(
              Colors.black54, BlendMode.srcOut),
          child: Stack(
            children: [
              Container(color: Colors.transparent),
              Center(
                child: Container(
                  width: cutSize, height: cutSize,
                  decoration: BoxDecoration(
                      color: Colors.red,
                      borderRadius: BorderRadius.circular(16)),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          width: cutSize, height: cutSize,
          child: CustomPaint(
            painter: _CornerPainter(
                color: clr,
                cornerSize: corner,
                strokeWidth: stroke),
          ),
        ),
      ],
    );
  }
}

class _CornerPainter extends CustomPainter {
  final Color  color;
  final double cornerSize;
  final double strokeWidth;
  const _CornerPainter({
    required this.color,
    required this.cornerSize,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color       = color
      ..strokeWidth = strokeWidth
      ..strokeCap   = StrokeCap.round
      ..style       = PaintingStyle.stroke;

    final w = size.width;
    final h = size.height;
    final c = cornerSize;

    canvas.drawLine(Offset(0, c),     Offset(0, 0),     paint);
    canvas.drawLine(Offset(0, 0),     Offset(c, 0),     paint);
    canvas.drawLine(Offset(w - c, 0), Offset(w, 0),     paint);
    canvas.drawLine(Offset(w, 0),     Offset(w, c),     paint);
    canvas.drawLine(Offset(0, h - c), Offset(0, h),     paint);
    canvas.drawLine(Offset(0, h),     Offset(c, h),     paint);
    canvas.drawLine(Offset(w - c, h), Offset(w, h),     paint);
    canvas.drawLine(Offset(w, h - c), Offset(w, h),     paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}