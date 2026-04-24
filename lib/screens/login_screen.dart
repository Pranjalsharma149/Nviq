// lib/screens/login_screen.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:http/http.dart' as http;

import '../services/firebase_service.dart';
import '../services/api_service.dart';
import '../config/server_config.dart';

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

  // ── Phone step controllers ─────────────────────────────────────────────────
  final _phoneCtrl = TextEditingController();

  // ── OTP step ───────────────────────────────────────────────────────────────
  final List<TextEditingController> _boxes =
      List.generate(6, (_) => TextEditingController());
  final List<FocusNode> _foci = List.generate(6, (_) => FocusNode());

  // ── State ──────────────────────────────────────────────────────────────────
  bool    _otpSent = false;
  bool    _loading = false;
  String  _verId   = '';
  String? _error;
  int     _resend  = 0;
  Timer?  _timer;

  // ── Animation ──────────────────────────────────────────────────────────────
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    _timer?.cancel();
    _phoneCtrl.dispose();
    for (final c in _boxes) c.dispose();
    for (final f in _foci)  f.dispose();
    super.dispose();
  }

  String get _otp => _boxes.map((c) => c.text).join();

  void _err(String? m) => setState(() => _error = m);

  void _startTimer() {
    _resend = 30;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) { t.cancel(); return; }
      setState(() { if (--_resend <= 0) t.cancel(); });
    });
  }

  // ── Send OTP ───────────────────────────────────────────────────────────────
  Future<void> _sendOtp() async {
    final raw = _phoneCtrl.text.trim();
    if (raw.isEmpty)     { _err('Enter your phone number'); return; }
    if (raw.length < 10) { _err('Enter a valid 10-digit number'); return; }

    final phone = raw.startsWith('+') ? raw : '+91$raw';
    setState(() { _loading = true; _error = null; });

    // ✅ TEST MODE — skip Firebase for test number
    if (ServerConfig.testMode && raw == ServerConfig.testPhone) {
      await Future.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;
      setState(() { _otpSent = true; _loading = false; });
      _startTimer();
      Future.delayed(
        const Duration(milliseconds: 100),
        () => _foci[0].requestFocus(),
      );
      return;
    }

    await FirebaseService().sendPhoneOtp(
      phoneNumber: phone,
      onCodeSent: (vid) {
        if (!mounted) return;
        setState(() { _verId = vid; _otpSent = true; _loading = false; });
        _startTimer();
        Future.delayed(
          const Duration(milliseconds: 100),
          () => _foci[0].requestFocus(),
        );
      },
      onError: (e) {
        if (!mounted) return;
        setState(() { _loading = false; _error = e; });
      },
    );
  }

  // ── Verify OTP ─────────────────────────────────────────────────────────────
  Future<void> _verify() async {
    if (_otp.length < 6) { _err('Enter all 6 digits'); return; }
    setState(() { _loading = true; _error = null; });

    try {
      final phone = _phoneCtrl.text.trim().startsWith('+')
          ? _phoneCtrl.text.trim()
          : '+91${_phoneCtrl.text.trim()}';

      // ✅ TEST MODE — get real JWT token from backend then navigate
      if (ServerConfig.testMode &&
          _otp == ServerConfig.testOtp &&
          (_phoneCtrl.text.trim() == ServerConfig.testPhone)) {
        await Future.delayed(const Duration(milliseconds: 600));
        if (!mounted) return;

        // ✅ Call backend to get real JWT token so all API calls work
        try {
          final response = await http.post(
            Uri.parse('${ServerConfig.serverUrl}/api/auth/phone-login'),
            headers: {
              'Content-Type': 'application/json',
              'ngrok-skip-browser-warning': 'true',
            },
            body: jsonEncode({
              'phone':       '+91${ServerConfig.testPhone}',
              'name':        'Test User',
              'firebaseUid': 'test_mode_uid',
            }),
          ).timeout(const Duration(seconds: 10));

          final data = jsonDecode(response.body) as Map<String, dynamic>;
          if (data['success'] == true && data['token'] != null) {
            await ApiService.saveToken(data['token'] as String);
          } else {
            debugPrint('⚠️ Token fetch failed: ${data['message']}');
          }
        } catch (e) {
          // Non-fatal — app still navigates, API calls may fail silently
          debugPrint('⚠️ Test login token fetch error: $e');
        }

        if (!mounted) return;
        HapticFeedback.heavyImpact();
        Navigator.pushReplacementNamed(context, '/home');
        return;
      }

      // ✅ REAL Firebase OTP flow
      final user = await FirebaseService().verifyOtpAndLogin(
        verificationId: _verId,
        otp:            _otp,
        phoneNumber:    phone,
      );

      if (!mounted) return;
      if (user != null) {
        // ✅ Also get backend token for real users
        try {
          final response = await http.post(
            Uri.parse('${ServerConfig.serverUrl}/api/auth/phone-login'),
            headers: {
              'Content-Type': 'application/json',
              'ngrok-skip-browser-warning': 'true',
            },
            body: jsonEncode({
              'phone':       phone,
              'name':        user.displayName ?? 'Fleet User',
              'firebaseUid': user.uid,
            }),
          ).timeout(const Duration(seconds: 10));

          final data = jsonDecode(response.body) as Map<String, dynamic>;
          if (data['success'] == true && data['token'] != null) {
            await ApiService.saveToken(data['token'] as String);
          }
        } catch (e) {
          debugPrint('⚠️ Real login token fetch error: $e');
        }

        if (!mounted) return;
        HapticFeedback.heavyImpact();
        Navigator.pushReplacementNamed(context, '/home');
      } else {
        _err('Login failed — please try again');
      }
    } catch (e) {
      _err(e.toString().replaceAll('Exception:', '').trim());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _resendOtp() {
    for (final c in _boxes) c.clear();
    setState(() { _otpSent = false; _error = null; _resend = 0; });
  }

  // ══════════════════════════════════════════════════════════════════════════
  // BUILD
  // ══════════════════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: Stack(children: [
        _background(),
        SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const SizedBox(height: 60),
                _logo(),
                const SizedBox(height: 48),
                _heading(),
                const SizedBox(height: 36),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 380),
                  transitionBuilder: (child, anim) => SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0.08, 0), end: Offset.zero)
                        .animate(CurvedAnimation(
                            parent: anim, curve: Curves.easeOut)),
                    child: FadeTransition(opacity: anim, child: child),
                  ),
                  child: _otpSent ? _otpStep() : _phoneStep(),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 18),
                  _errorBanner(),
                ],
                const SizedBox(height: 28),
                _primaryBtn(),
                if (_otpSent) ...[
                  const SizedBox(height: 24),
                  _resendRow(),
                ],
                const SizedBox(height: 32),
                // ── Test mode badge ──────────────────────────────────────
                if (ServerConfig.testMode)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.amber.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color: Colors.amber.withOpacity(0.25)),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.science_rounded,
                          color: Colors.amber, size: 13),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Test mode · ${ServerConfig.testPhone} · ${ServerConfig.testOtp}',
                          style: GoogleFonts.poppins(
                              color: Colors.amber, fontSize: 11),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      ),
                    ]),
                  ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ]),
    );
  }

  // ── Animated Background ────────────────────────────────────────────────────
  Widget _background() => AnimatedBuilder(
    animation: _pulse,
    builder: (_, __) => Container(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(
              -0.3 + _pulse.value * 0.2,
              -0.9 + _pulse.value * 0.1),
          radius: 1.1,
          colors: [
            _glow.withOpacity(0.18),
            _blue.withOpacity(0.06),
            _bg.withOpacity(0),
          ],
        ),
      ),
    ),
  );

  // ── Logo ───────────────────────────────────────────────────────────────────
  Widget _logo() => Column(children: [
    AnimatedBuilder(
      animation: _pulse,
      builder: (_, child) => Container(
        width: 86, height: 86,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xff2563eb), Color(0xff3b82f6)],
          ),
          borderRadius: BorderRadius.circular(26),
          boxShadow: [
            BoxShadow(
              color: _blue.withOpacity(0.3 + _pulse.value * 0.2),
              blurRadius: 28 + _pulse.value * 10,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: child,
      ),
      child: const Icon(Icons.location_on_rounded,
          color: Colors.white, size: 44),
    )
        .animate()
        .fadeIn(duration: 700.ms)
        .scale(
          begin: const Offset(0.5, 0.5),
          curve: Curves.elasticOut,
          duration: 900.ms),
    const SizedBox(height: 14),
    Row(mainAxisSize: MainAxisSize.min, children: [
      Text('NV',
          style: GoogleFonts.poppins(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.bold,
              letterSpacing: 4)),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
            color: _blue, borderRadius: BorderRadius.circular(5)),
        child: Text('IQ',
            style: GoogleFonts.poppins(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.bold,
                letterSpacing: 2)),
      ),
    ]).animate().fadeIn(delay: 350.ms),
  ]);

  // ── Heading ────────────────────────────────────────────────────────────────
  Widget _heading() => Column(children: [
    Text(
      _otpSent ? 'Enter OTP' : 'Welcome',
      textAlign: TextAlign.center,
      style: GoogleFonts.poppins(
          color: Colors.white,
          fontSize: 32,
          fontWeight: FontWeight.bold,
          height: 1.1),
    ).animate(key: ValueKey(_otpSent)).fadeIn(duration: 300.ms),
    const SizedBox(height: 8),
    Text(
      _otpSent
          ? 'Code sent to +91 ${_phoneCtrl.text.trim()}'
          : 'Sign in with your phone number',
      textAlign: TextAlign.center,
      style: GoogleFonts.poppins(
          color: Colors.white38, fontSize: 14, height: 1.5),
    ).animate(key: ValueKey('sub$_otpSent')).fadeIn(duration: 300.ms),
  ]);

  // ── Phone Step ─────────────────────────────────────────────────────────────
  Widget _phoneStep() => Column(
    key: const ValueKey('phone'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withOpacity(0.07)),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.3),
                blurRadius: 12,
                offset: const Offset(0, 4)),
          ],
        ),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(
                horizontal: 16, vertical: 18),
            decoration: BoxDecoration(
              border: Border(
                  right: BorderSide(
                      color: Colors.white.withOpacity(0.07))),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Text('🇮🇳', style: TextStyle(fontSize: 20)),
              const SizedBox(width: 8),
              Text('+91',
                  style: GoogleFonts.poppins(
                      color: Colors.white70,
                      fontSize: 15,
                      fontWeight: FontWeight.w500)),
              const SizedBox(width: 4),
              const Icon(Icons.keyboard_arrow_down_rounded,
                  color: Colors.white30, size: 18),
            ]),
          ),
          Expanded(
            child: TextField(
              controller:   _phoneCtrl,
              keyboardType: TextInputType.phone,
              autofocus:    true,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(10),
              ],
              style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontSize: 18,
                  letterSpacing: 2,
                  fontWeight: FontWeight.w500),
              decoration: InputDecoration(
                hintText: '9876543210',
                hintStyle: GoogleFonts.poppins(
                    color: Colors.white12,
                    fontSize: 17,
                    letterSpacing: 1),
                border:         InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 18),
              ),
              onSubmitted: (_) => _sendOtp(),
            ),
          ),
        ]),
      ),
    ],
  ).animate().fadeIn(duration: 250.ms);

  // ── OTP Step ───────────────────────────────────────────────────────────────
  Widget _otpStep() => Column(
    key: const ValueKey('otp'),
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: List.generate(6, _box),
      ),
    ],
  ).animate().fadeIn(duration: 250.ms);

  Widget _box(int i) {
    final filled  = _boxes[i].text.isNotEmpty;
    final focused = _foci[i].hasFocus;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: 46, height: 58,
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: focused
              ? _blue
              : filled
                  ? _blue.withOpacity(0.5)
                  : Colors.white.withOpacity(0.08),
          width: focused ? 2 : 1.5,
        ),
        boxShadow: focused
            ? [BoxShadow(color: _blue.withOpacity(0.25), blurRadius: 12)]
            : null,
      ),
      child: TextField(
        controller:   _boxes[i],
        focusNode:    _foci[i],
        keyboardType: TextInputType.number,
        textAlign:    TextAlign.center,
        maxLength:    1,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        style: GoogleFonts.poppins(
            color: Colors.white,
            fontSize: 24,
            fontWeight: FontWeight.bold),
        decoration: const InputDecoration(
          counterText: '', border: InputBorder.none,
        ),
        onChanged: (val) {
          setState(() {});
          if (val.isNotEmpty) {
            if (i < 5) _foci[i + 1].requestFocus();
            if (_otp.length == 6 && !_loading) _verify();
          } else if (val.isEmpty && i > 0) {
            _foci[i - 1].requestFocus();
          }
        },
        onTap: () => setState(() {}),
      ),
    );
  }

  // ── Error Banner ───────────────────────────────────────────────────────────
  Widget _errorBanner() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    decoration: BoxDecoration(
      color: const Color(0xff1a0505),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Colors.red.withOpacity(0.25)),
    ),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Icon(Icons.error_outline_rounded,
          color: Color(0xffef4444), size: 18),
      const SizedBox(width: 10),
      Expanded(
        child: Text(_error!,
            style: GoogleFonts.poppins(
                color: const Color(0xffef4444),
                fontSize: 12,
                height: 1.5)),
      ),
    ]),
  ).animate().fadeIn(duration: 200.ms).shake(
      hz: 4, offset: const Offset(3, 0));

  // ── Primary Button ─────────────────────────────────────────────────────────
  Widget _primaryBtn() => SizedBox(
    width: double.infinity,
    height: 58,
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: _loading
            ? LinearGradient(colors: [
                _blue.withOpacity(0.3),
                _blue2.withOpacity(0.3),
              ])
            : const LinearGradient(
                colors: [Color(0xff2563eb), Color(0xff3b82f6)],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight),
        borderRadius: BorderRadius.circular(18),
        boxShadow: _loading
            ? []
            : [
                BoxShadow(
                    color: _blue.withOpacity(0.35),
                    blurRadius: 20,
                    offset: const Offset(0, 6))
              ],
      ),
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          shadowColor:     Colors.transparent,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18)),
        ),
        onPressed: _loading ? null : (_otpSent ? _verify : _sendOtp),
        child: _loading
            ? const SizedBox(
                width: 22, height: 22,
                child: CircularProgressIndicator(
                    color: Colors.white, strokeWidth: 2.5))
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    _otpSent
                        ? Icons.verified_rounded
                        : Icons.arrow_forward_rounded,
                    color: Colors.white, size: 20),
                  const SizedBox(width: 10),
                  Text(
                    _otpSent ? 'Verify & Continue' : 'Send OTP',
                    style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 16)),
                ]),
      ),
    ),
  );

  // ── Resend Row ─────────────────────────────────────────────────────────────
  Widget _resendRow() => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Text("Didn't receive it? ",
          style: GoogleFonts.poppins(
              color: Colors.white38, fontSize: 13)),
      if (_resend > 0)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.05),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text('Resend in ${_resend}s',
              style: GoogleFonts.poppins(
                  color: Colors.white38, fontSize: 12)),
        )
      else
        GestureDetector(
          onTap: _resendOtp,
          child: Container(
            padding: const EdgeInsets.symmetric(
                horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: _blue.withOpacity(0.12),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _blue.withOpacity(0.3)),
            ),
            child: Text('Resend OTP',
                style: GoogleFonts.poppins(
                    color: _blue,
                    fontSize: 12,
                    fontWeight: FontWeight.bold)),
          ),
        ),
    ],
  );
}

extension on Map<String, dynamic> {
  get uid => true;
  
  String? get displayName => null;
}