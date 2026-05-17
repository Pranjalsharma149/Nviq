// lib/screens/recovery_screen.dart
//
// NVIQ Fleet — Account Recovery Screen (FIXED)
//
// ✅ Features:
//   1. Phone verification via Firebase OTP
//   2. PIN reset after verification
//   3. Smooth animations
//   4. Error handling
//   5. ✨ FIXED: Proper PIN reset flow

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../services/firebase_service.dart';
import '../services/pin_service.dart';
import 'pin_screen.dart';

class RecoveryScreen extends StatefulWidget {
  const RecoveryScreen({super.key});

  @override
  State<RecoveryScreen> createState() => _RecoveryScreenState();
}

class _RecoveryScreenState extends State<RecoveryScreen>
    with TickerProviderStateMixin {

  static const _bg    = Color(0xff08080c);
  static const _card  = Color(0xff111827);
  static const _blue  = Color(0xff3b82f6);
  static const _blue2 = Color(0xff2563eb);
  static const _glow  = Color(0xff1d4ed8);
  static const _green = Color(0xff10b981);

  final _phoneCtrl = TextEditingController();
  final List<TextEditingController> _otpBoxes =
      List.generate(6, (_) => TextEditingController());
  final List<FocusNode> _otpFoci = List.generate(6, (_) => FocusNode());

  bool    _otpSent      = false;
  bool    _loading      = false;
  String? _error;
  String  _loadingMsg   = '';
  String  _verId        = '';
  int     _resendTimer  = 0;
  Timer?  _timer;
  String  _phoneNumber  = ''; // ✨ FIXED: Store verified phone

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
    for (final c in _otpBoxes) c.dispose();
    for (final f in _otpFoci) f.dispose();
    super.dispose();
  }

  String get _otp => _otpBoxes.map((c) => c.text).join();
  void _err(String? m) => setState(() => _error = m);
  void _clearError() => setState(() => _error = null);

  void _startResendTimer() {
    _resendTimer = 30;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) { t.cancel(); return; }
      setState(() { if (--_resendTimer <= 0) t.cancel(); });
    });
  }

  Future<void> _sendOtp() async {
    final raw = _phoneCtrl.text.trim();
    if (raw.isEmpty) { _err('Enter your phone number'); return; }
    if (raw.length < 10) { _err('Enter a valid 10-digit number'); return; }

    _clearError();
    final phone = raw.startsWith('+') ? raw : '+91$raw';

    setState(() => _loading = true);

    await FirebaseService().sendPhoneOtp(
      phoneNumber: phone,
      onCodeSent: (vid) {
        if (!mounted) return;
        setState(() {
          _verId   = vid;
          _otpSent = true;
          _loading = false;
          _phoneNumber = phone; // ✨ FIXED: Save phone for later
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

  Future<void> _verifyOtp() async {
    if (_otp.length < 6) { _err('Enter all 6 digits'); return; }

    _clearError();
    setState(() => _loading = true);

    try {
      if (mounted) setState(() => _loadingMsg = 'Verifying…');

      final user = await FirebaseService().verifyOtpAndLogin(
        verificationId: _verId,
        otp: _otp,
        phoneNumber: _phoneNumber,
      );

      if (!mounted) return;

      if (user == null) {
        _err('Verification failed. Try again.');
        setState(() => _loading = false);
        return;
      }

      if (!mounted) return;
      HapticFeedback.heavyImpact();

      // ✨ FIXED: Clear old PIN and go to setup mode
      await PinService.clearPin();

      if (!mounted) return;

      // Route to PIN setup for reset
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => PinScreen(mode: PinMode.setup, phone: _phoneNumber),
        ),
      );

    } catch (e) {
      if (mounted) {
        _err('Verification failed: ${e.toString()}');
        setState(() => _loading = false);
      }
    }
  }

  void _editPhoneNumber() {
    for (final c in _otpBoxes) c.clear();
    setState(() { 
      _otpSent = false; 
      _error = null; 
      _resendTimer = 0;
      _phoneNumber = ''; // ✨ FIXED: Clear phone
    });
  }

  void _resendOtp() {
    for (final c in _otpBoxes) c.clear();
    setState(() => _error = null);
    _sendOtp();
  }

  @override
  Widget build(BuildContext context) {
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
                  _headerSection(),
                  const SizedBox(height: 56),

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
                  _backButton(),
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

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

  Widget _headerSection() => Column(
    children: [
      Container(
        width: 100, height: 100,
        decoration: BoxDecoration(
          color: _blue.withOpacity(0.08),
          borderRadius: BorderRadius.circular(28),
          border:
              Border.all(color: _blue.withOpacity(0.15), width: 1.5),
        ),
        child: const Icon(Icons.lock_reset_rounded,
            color: Color(0xff3b82f6), size: 52),
      )
          .animate()
          .fadeIn(duration: 600.ms)
          .scale(
            begin: const Offset(0.85, 0.85),
            end:   const Offset(1.0, 1.0),
            duration: 700.ms,
            curve: Curves.easeOut,
          ),
      const SizedBox(height: 28),
      Text(
        'Recover Your Account',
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
            : 'We\'ll send you an OTP to reset your PIN',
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

  Widget _backButton() => TextButton.icon(
    onPressed: () => Navigator.pop(context),
    icon: const Icon(Icons.arrow_back_ios_new,
        color: Colors.white, size: 16),
    label: Text('Back to Login',
        style: GoogleFonts.poppins(
            color: Colors.white.withOpacity(0.6),
            fontSize: 13,
            fontWeight: FontWeight.w500)),
  );
}