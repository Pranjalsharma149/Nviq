// lib/screens/login_screen.dart
//
// NVIQ Fleet — Persistent PIN Authentication
//
// ✅ FIXED FLOW:
//   1. FIRST-TIME: OTP → PIN Setup → Dashboard (save token + pin flag)
//   2. SUBSEQUENT LAUNCHES: Check token valid → Go directly to PIN verification
//   3. TOKEN EXPIRED (1 year): Ask for OTP to refresh
//   4. FORGOT PIN: Ask for OTP to reset PIN
//   5. LOGOUT: Clear all data → Back to OTP
//   6. UNINSTALL: All data cleared → First-time flow again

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
import '../services/pin_service.dart';
import '../config/server_config.dart';
import 'pin_screen.dart';
import 'dashboard_screen.dart';

const String kApkDownloadUrl = 'https://nviq.app/download';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with TickerProviderStateMixin {

  // ── Colors ────────────────────────────────────────────────────────────
  static const _bg    = Color(0xff04060f);
  static const _card  = Color(0xff121829);
  static const _blue  = Color(0xff3b82f6);
  static const _blue2 = Color(0xff1d4ed8);
  static const _glow  = Color(0xff1e3a8a);
  static const _green = Color(0xff10b981);

  // ── SharedPrefs Keys ──────────────────────────────────────────────────
  static const _kPendingReferral      = 'pending_referral_code';
  static const _kUserPhone            = 'user_phone';
  static const _kUserRegistered       = 'user_registered';
  static const _kAuthToken            = 'auth_token';
  static const _kFirstLoginTimestamp  = 'first_login_timestamp';
  static const _kPinSetup             = 'pin_setup_complete'; // ✅ KEY: PIN exists
  static const _kFirebaseUid          = 'firebase_uid';
  static const _kUserName             = 'user_name';
  static const _kTokenExpiry          = 'token_expiry'; // Track when token expires

  // ── Controllers ───────────────────────────────────────────────────────
  final _phoneCtrl    = TextEditingController();
  final _referralCtrl = TextEditingController();
  final List<TextEditingController> _otpBoxes =
      List.generate(6, (_) => TextEditingController());
  final List<FocusNode> _otpFoci = List.generate(6, (_) => FocusNode());

  // ── State ─────────────────────────────────────────────────────────────
  bool    _checkingAuth              = true;
  bool    _otpSent                   = false;
  bool    _loading                   = false;
  bool    _showReferral              = false;
  bool    _referralValid             = false;
  bool    _referralChecking          = false;
  
  String  _referralHint              = '';
  String  _verId                     = '';
  String? _error;
  String  _loadingMsg                = '';
  int     _resendTimer               = 0;
  Timer?  _timer;
  Timer?  _referralDebounce;

  @override
  void initState() {
    super.initState();

    _preWarmServer();
    _checkAuthStatus(); // ✅ Determine whether to show OTP or PIN
  }

  @override
  void dispose() {
    _timer?.cancel();
    _referralDebounce?.cancel();
    _phoneCtrl.dispose();
    _referralCtrl.dispose();
    for (final c in _otpBoxes) c.dispose();
    for (final f in _otpFoci) f.dispose();
    super.dispose();
  }

  // ══════════════════════════════════════════════════════════════════════
  // AUTHENTICATION STATUS CHECK — THE CORE FIX
  // ══════════════════════════════════════════════════════════════════════
  
  /// ✅ MAIN FIX: Check if user has completed PIN setup.
  /// If yes, go directly to PIN verification (no OTP needed).
  /// If no, show OTP/phone screen.
  Future<void> _checkAuthStatus() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      
      // ✅ Check if user has ALREADY completed PIN setup
      final pinSetup = prefs.getBool(_kPinSetup) ?? false;
      final token = prefs.getString(_kAuthToken) ?? '';
      final userPhone = prefs.getString(_kUserPhone) ?? '';

      debugPrint('🔍 Auth Check → PIN Setup: $pinSetup, Token exists: ${token.isNotEmpty}');

      // ════════════════════════════════════════════════════════════════
      // ✅ SCENARIO 1: User has completed setup before
      // Just verify PIN, don't ask for OTP again
      // ════════════════════════════════════════════════════════════════
      if (pinSetup && token.isNotEmpty && userPhone.isNotEmpty) {
        debugPrint('✅ User has PIN setup, checking token validity...');

        // Validate token is still good
        final tokenValid = await _validateToken(token);
        
        if (!mounted) return;

        if (tokenValid) {
          // Token still valid, go straight to PIN verification
          debugPrint('✅ Token valid → Direct to PIN verification');
          await ApiService.saveToken(token);
          
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => PinScreen(mode: PinMode.verify, phone: userPhone),
            ),
          );
          return;
        } else {
          // Token expired - check if needs annual refresh
          debugPrint('⚠️ Token expired, checking for annual refresh...');
          if (await _needsAnnualRefresh(prefs)) {
            // Trigger OTP for annual refresh
            debugPrint('📅 Annual refresh needed → Show OTP');
            if (mounted) {
              setState(() {
                _phoneCtrl.text = userPhone;
                _otpSent = false;
                _checkingAuth = false;
              });
              _loadPendingReferral();
            }
            return;
          }
        }
      }

      // ════════════════════════════════════════════════════════════════
      // ✅ SCENARIO 2: First-time user or data was cleared
      // Show OTP/phone screen
      // ════════════════════════════════════════════════════════════════
      debugPrint('🆕 First-time user or data cleared → Show OTP screen');
      if (mounted) {
        setState(() {
          _otpSent = false;
          _checkingAuth = false;
        });
        _loadPendingReferral();
      }

    } catch (e) {
      debugPrint('❌ Auth check error: $e');
      if (mounted) {
        setState(() => _checkingAuth = false);
      }
    }
  }

  /// Check if 1 year has passed since first login
  Future<bool> _needsAnnualRefresh(SharedPreferences prefs) async {
    try {
      final timestamp = prefs.getInt(_kFirstLoginTimestamp) ?? 0;
      if (timestamp == 0) return false;

      final lastLogin = DateTime.fromMillisecondsSinceEpoch(timestamp);
      final now = DateTime.now();
      final daysPassed = now.difference(lastLogin).inDays;

      debugPrint('📅 Days since first login: $daysPassed');
      
      return daysPassed >= 365; // Annual refresh needed
    } catch (e) {
      debugPrint('Annual refresh check error: $e');
      return false;
    }
  }

  /// Validate token with backend
  Future<bool> _validateToken(String token) async {
    try {
      if (token.isEmpty) return false;

      await ApiService.saveToken(token);

      final response = await http.get(
        Uri.parse('${ServerConfig.serverUrl}/api/auth/validate'),
        headers: {
          'Authorization': 'Bearer $token',
          'ngrok-skip-browser-warning': 'true',
        },
      ).timeout(const Duration(seconds: 10));

      final isValid = response.statusCode == 200;
      debugPrint(isValid ? '✅ Token valid' : '⚠️ Token expired (${response.statusCode})');
      return isValid;
    } catch (e) {
      debugPrint('Token validation error: $e');
      return false;
    }
  }

  // ── Save registration data ────────────────────────────────────────────
  Future<void> _saveRegistration({
    required String token,
    required String phone,
    required String firebaseUid,
    required String name,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      
      // ✅ These are the CRITICAL flags
      await prefs.setBool(_kUserRegistered, true);
      await prefs.setBool(_kPinSetup, true); // ✅ Mark that PIN is set up
      await prefs.setString(_kUserPhone, phone);
      await prefs.setString(_kAuthToken, token);
      await prefs.setString(_kFirebaseUid, firebaseUid);
      await prefs.setString(_kUserName, name);
      
      // Set first login timestamp for annual refresh tracking
      final now = DateTime.now().millisecondsSinceEpoch;
      await prefs.setInt(_kFirstLoginTimestamp, now);
      
      // Set token expiry (1 year from now)
      final expiryMs = now + (365 * 24 * 60 * 60 * 1000);
      await prefs.setInt(_kTokenExpiry, expiryMs);
      
      debugPrint('✅ Registration saved with PIN setup flag');
    } catch (e) {
      debugPrint('Error saving registration: $e');
    }
  }

  /// Update token on successful PIN login or annual refresh
  Future<void> _updateToken(String newToken) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kAuthToken, newToken);
      
      // Update timestamp on successful login
      final now = DateTime.now().millisecondsSinceEpoch;
      await prefs.setInt(_kFirstLoginTimestamp, now);
      
      // Set token expiry (1 year from now)
      final expiryMs = now + (365 * 24 * 60 * 60 * 1000);
      await prefs.setInt(_kTokenExpiry, expiryMs);
      
      await ApiService.saveToken(newToken);
      debugPrint('✅ Token updated');
    } catch (e) {
      debugPrint('Error updating token: $e');
    }
  }

  /// Clear ALL registration data (on logout)
  Future<void> _clearRegistration() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kUserRegistered);
      await prefs.remove(_kPinSetup); // ✅ This forces OTP on next launch
      await prefs.remove(_kUserPhone);
      await prefs.remove(_kAuthToken);
      await prefs.remove(_kFirstLoginTimestamp);
      await prefs.remove(_kFirebaseUid);
      await prefs.remove(_kUserName);
      await prefs.remove(_kTokenExpiry);
      debugPrint('✅ All registration data cleared → OTP required on next launch');
    } catch (e) {
      debugPrint('Error clearing registration: $e');
    }
  }

  // ── Load pending referral ──────────────────────────────────────────────
  Future<void> _loadPendingReferral() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_kPendingReferral) ?? '';
      if (saved.isNotEmpty && mounted) {
        _referralCtrl.text = saved;
        setState(() => _showReferral = true);
        _validateReferralCode(saved);
      }
    } catch (e) {
      debugPrint('Error loading referral: $e');
    }
  }

  // ── Validate referral code ─────────────────────────────────────────────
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

  // ── QR Code Scanner ────────────────────────────────────────────────────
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

  // ── OTP helpers ────────────────────────────────────────────────────────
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

  // ── Server helpers ─────────────────────────────────────────────────────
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

  // ── Fetch JWT from backend ─────────────────────────────────────────────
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

      final data = jsonDecode(response.body) as Map<String, dynamic>;

      if (data['success'] == true && data['token'] != null) {
        final token = data['token'] as String;
        await ApiService.saveToken(token);
        return token;
      }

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

  // ══════════════════════════════════════════════════════════════════════
  // SEND OTP (First-time, forgot PIN, or annual refresh)
  // ══════════════════════════════════════════════════════════════════════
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

    // ── Send Firebase OTP ──────────────────────────────────────────────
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

  // ══════════════════════════════════════════════════════════════════════
  // VERIFY OTP (First-time, forgot PIN, or annual refresh)
  // Routes to PIN setup on first-time, or PIN verify on annual refresh
  // ══════════════════════════════════════════════════════════════════════
  Future<void> _verifyOtp() async {
    if (_otp.length < 6) { _err('Enter all 6 digits'); return; }

    _clearError();
    setState(() => _loading = true);

    try {
      final rawPhone = _phoneCtrl.text.trim();
      final phone    = rawPhone.startsWith('+') ? rawPhone : '+91$rawPhone';

      if (mounted) setState(() => _loadingMsg = 'Verifying…');

      // ── Verify OTP with Firebase ──────────────────────────────────────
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

      // ── Get JWT from backend ──────────────────────────────────────────
      final token = await _fetchToken(
        phone:       phone,
        name:        (user['displayName'] as String?) ?? 'User',
        firebaseUid: (user['uid'] as String?) ?? '',
      );

      if (!mounted) return;
      if (token == null) return;

      await _applyPendingReferral(phone);

      if (!mounted) return;

      // Check if this is first-time or returning user
      final prefs = await SharedPreferences.getInstance();
      final isFirstTime = !(prefs.getBool(_kPinSetup) ?? false);

      if (isFirstTime) {
        // ── FIRST-TIME: Route to PIN SETUP ────────────────────────────
        debugPrint('🆕 First-time user → PIN setup');
        await _saveRegistration(
          token: token,
          phone: phone,
          firebaseUid: (user['uid'] as String?) ?? '',
          name: (user['displayName'] as String?) ?? 'User',
        );

        if (!mounted) return;
        HapticFeedback.heavyImpact();

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => PinScreen(mode: PinMode.setup, phone: phone),
          ),
        );
      } else {
        // ── RETURNING: Annual refresh → Update token & verify PIN ──
        debugPrint('🔄 Returning user → Token refreshed');
        await _updateToken(token);

        if (!mounted) return;
        HapticFeedback.heavyImpact();

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => PinScreen(mode: PinMode.verify, phone: phone),
          ),
        );
      }

    } catch (e) {
      final errMsg = e.toString().replaceAll('Exception:', '').trim();
      _err(errMsg.isEmpty ? 'Something went wrong. Please try again.' : errMsg);
    } finally {
      if (mounted) setState(() { _loading = false; _loadingMsg = ''; });
    }
  }

  // ── Apply pending referral ─────────────────────────────────────────────
  Future<void> _applyPendingReferral(String phone) async {
    try {
      final prefs   = await SharedPreferences.getInstance();
      final refCode = prefs.getString(_kPendingReferral) ?? '';
      if (refCode.isEmpty) return;
      final ok = await ReferralService.applyReferralCode(refCode, phone);
      if (ok) {
        await prefs.remove(_kPendingReferral);
        debugPrint('✅ Referral applied');
      }
    } catch (e) {
      debugPrint('Referral error: $e');
    }
  }

  // ── Edit / Resend helpers ──────────────────────────────────────────────
  void _editPhoneNumber() {
    for (final c in _otpBoxes) c.clear();
    setState(() { _otpSent = false; _error = null; _resendTimer = 0; });
  }

  void _resendOtp() {
    for (final c in _otpBoxes) c.clear();
    setState(() => _error = null);
    _sendOtp();
  }

  // ── Share app ───────────────────────────────────────────────────────────
  void _shareApp() {
    final code = _referralCtrl.text.trim();
    final String shareText;
    if (code.isNotEmpty) {
      final link = '$kApkDownloadUrl?ref=${Uri.encodeComponent(code)}';
      shareText  = '🚀 Manage your fleet with NVIQ!\n\nDownload: $link';
    } else {
      shareText = '🚀 Manage your fleet with NVIQ!\n\nDownload: $kApkDownloadUrl';
    }
    Share.share(shareText, subject: 'Download NVIQ Fleet App');
  }

  // ══════════════════════════════════════════════════════════════════════
  // BUILD
  // ══════════════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    if (_checkingAuth) return _splashLoader();

    return Scaffold(
      backgroundColor: _bg,
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          _background(),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: IntrinsicHeight(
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

                          const Spacer(),
                          const SizedBox(height: 40),
                          _shareAppButton(),
                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
                  ),
                );
              }
            ),
          ),
        ],
      ),
    );
  }

  // ── UI Widgets ─────────────────────────────────────────────────────────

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

  Widget _background() => Container(color: _bg);

  Widget _logoSection() => Column(
    children: [
      SizedBox(
        width: 100, height: 100,
        child: Image.asset('assets/images/nviq.png', fit: BoxFit.contain),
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

  Widget _headingSection() => Align(
    alignment: Alignment.centerLeft,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _otpSent ? 'Verify OTP' : 'Welcome to NVIQ',
          style: GoogleFonts.poppins(
            color: Colors.white, fontSize: 30,
            fontWeight: FontWeight.w700, height: 1.2,
            letterSpacing: -0.5,
          ),
          textAlign: TextAlign.left,
        ).animate().fadeIn(duration: 500.ms),
        const SizedBox(height: 12),
        if (_otpSent)
          Text.rich(
            TextSpan(
              text: 'Code sent to ',
              style: GoogleFonts.poppins(
                color: Colors.white.withOpacity(0.6),
                fontSize: 13, height: 1.4, fontWeight: FontWeight.w400,
              ),
              children: [
                TextSpan(
                  text: '+91 ${_phoneCtrl.text.trim()}',
                  style: GoogleFonts.poppins(
                    color: _blue,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            textAlign: TextAlign.left,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ).animate().fadeIn(duration: 500.ms, delay: 100.ms)
        else
          Text(
            'Sign in to manage your fleet',
            style: GoogleFonts.poppins(
              color: Colors.white.withOpacity(0.6),
              fontSize: 14, height: 1.5, fontWeight: FontWeight.w400,
            ),
            textAlign: TextAlign.left,
          ).animate().fadeIn(duration: 500.ms, delay: 100.ms),
      ],
    ),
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
              color: Colors.white.withOpacity(0.06), width: 1.5),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.25),
                blurRadius: 16,
                offset: const Offset(0, 6)),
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
                          fontSize: 18,
                          fontWeight: FontWeight.w500)),
                ],
              ),
            ),
            Container(
                width: 1.5,
                height: 24,
                color: Colors.white.withOpacity(0.12)),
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
                    letterSpacing: 1.2),
                decoration: InputDecoration(
                  hintText: '9876543210',
                  hintStyle: GoogleFonts.poppins(
                      color: Colors.white.withOpacity(0.25),
                      fontSize: 18,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 1.2),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 16),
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
        const Icon(Icons.business_center_outlined,
            color: Color(0xff3b82f6), size: 18),
        const SizedBox(width: 8),
        Text(
          _showReferral ? 'Hide referral code' : 'Have a referral code?',
          style: GoogleFonts.poppins(
            color: const Color(0xff3b82f6),
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(width: 4),
        Icon(
          _showReferral
              ? Icons.keyboard_arrow_up_rounded
              : Icons.keyboard_arrow_down_rounded,
          color: const Color(0xff3b82f6),
          size: 18,
        ),
      ],
    ),
  );

  Widget _referralInputField() {
    final borderColor = _referralValid
        ? _green
        : (_referralHint.isNotEmpty && !_referralValid)
            ? Colors.redAccent
            : Colors.white.withOpacity(0.08);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          decoration: BoxDecoration(
            color: _card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor, width: 1.5),
          ),
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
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
                            : Icons.business_center_outlined,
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
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 1.5,
                  ),
                  decoration: InputDecoration(
                    hintText: 'NVIQ-XXXX or scan QR',
                    hintStyle: GoogleFonts.poppins(
                        color: Colors.white.withOpacity(0.25),
                        fontSize: 14,
                        letterSpacing: 0.5),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 0, vertical: 16),
                  ),
                  onChanged: _onReferralChanged,
                ),
              ),
              GestureDetector(
                onTap: _openQrScanner,
                child: Container(
                  margin: const EdgeInsets.only(right: 12),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _blue.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: _blue.withOpacity(0.25), width: 1),
                  ),
                  child: const Icon(Icons.qr_code_scanner_rounded,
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
      const SizedBox(height: 8),
    ],
  );

  Widget _otpBox(int index) {
    final isFocused = _otpFoci[index].hasFocus;
    final isFilled  = _otpBoxes[index].text.isNotEmpty;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: 48, height: 58,
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isFocused
              ? _blue
              : isFilled
                  ? _blue.withOpacity(0.5)
                  : Colors.white.withOpacity(0.08),
          width: isFocused ? 2 : 1.5,
        ),
        boxShadow: isFocused
            ? [
                BoxShadow(
                    color: _blue.withOpacity(0.25),
                    blurRadius: 16,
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
            fontSize: 24,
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

  Widget _changeNumberButton() => SizedBox(
    width: double.infinity,
    child: TextButton(
      onPressed: _editPhoneNumber,
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
              color: Colors.white.withOpacity(0.1), width: 1),
        ),
      ),
      child: Text('Change Number',
          style: GoogleFonts.poppins(
              color: Colors.white.withOpacity(0.6),
              fontSize: 14,
              fontWeight: FontWeight.w500)),
    ),
  );

  Widget _shareAppButton() => Column(
    children: [
      Text(
        'Know someone with a fleet?',
        style: GoogleFonts.poppins(
            color: Colors.white.withOpacity(0.3), fontSize: 13),
      ),
      const SizedBox(height: 12),
      SizedBox(
        width: double.infinity,
        child: Container(
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: Colors.white.withOpacity(0.08), width: 1.5),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: _shareApp,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.share_outlined,
                        color: Color(0xff60a5fa), size: 18),
                    const SizedBox(width: 8),
                    Text(
                      'Share NVIQ App',
                      style: GoogleFonts.poppins(
                        color: const Color(0xff60a5fa),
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

// ══════════════════════════════════════════════════════════════════════════
// QR SCANNER
// ══════════════════════════════════════════════════════════════════════════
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
                'Point camera at QR code',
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
            painter: const _CornerPainter(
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