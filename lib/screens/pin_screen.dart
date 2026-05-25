// lib/screens/pin_screen.dart
//
// NVIQ Fleet — PIN Entry Screen (REDESIGNED)
//
// ✅ Features:
//   1. 4-digit PIN entry with smooth animations
//   2. Setup mode (enter twice to confirm) and verify mode
//   3. Rate limiting with 60s lockout after 5 failed attempts
//   4. Countdown timer during lockout
//   5. Haptic feedback on all interactions
//   6. Error handling with visual shake
//   7. Session state management
//   8. Forgot PIN functionality

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/pin_service.dart';

enum PinMode { setup, verify }

class PinScreen extends StatefulWidget {
  final PinMode mode;
  final String phone;
  final int pinLength;

  const PinScreen({
    super.key,
    required this.mode,
    required this.phone,
    this.pinLength = 4,
  });

  @override
  State<PinScreen> createState() => _PinScreenState();
}

class _PinScreenState extends State<PinScreen>
    with SingleTickerProviderStateMixin {

  // ── SharedPrefs Keys ───────────────────────────────────────────────
  static const _kAuthToken = 'auth_token';
  static const _kPinSetup  = 'pin_setup_complete';

  // ── Design tokens (matches login_screen.dart) ──────────────────────
  static const _bg    = Color(0xff04060f);
  static const _card  = Color(0xff121829);
  static const _blue  = Color(0xff3b82f6);
  static const _red   = Color(0xffef4444);
  static const _amber = Color(0xfff59e0b);

  String  _pin        = '';
  String  _confirmPin = '';
  bool    _confirming = false;
  String? _error;
  bool    _shaking    = false;
  bool    _isLocked   = false;
  int     _lockoutSeconds = 0;

  late final AnimationController _shakeCtrl;
  Timer?  _lockoutTimer;

  @override
  void initState() {
    super.initState();
    _shakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _checkLockoutStatus();
  }

  @override
  void dispose() {
    _shakeCtrl.dispose();
    _lockoutTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkLockoutStatus() async {
    try {
      final remaining = await PinService.getRemainingLockoutSeconds(widget.phone);
      if (remaining > 0) {
        setState(() {
          _isLocked = true;
          _lockoutSeconds = remaining;
        });
        _startLockoutCountdown();
      }
    } catch (e) {
      debugPrint('Error checking lockout: $e');
    }
  }

  void _startLockoutCountdown() {
    _lockoutTimer?.cancel();
    _lockoutTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) { timer.cancel(); return; }
      setState(() {
        _lockoutSeconds--;
        if (_lockoutSeconds <= 0) {
          _isLocked = false;
          timer.cancel();
        }
      });
    });
  }

  String get _title {
    if (widget.mode == PinMode.verify) return 'Welcome Back';
    return _confirming ? 'Confirm PIN' : 'Set Your PIN';
  }

  String get _subtitle {
    if (widget.mode == PinMode.verify) {
      return 'Enter your PIN to access NVIQ';
    }
    return _confirming
        ? 'Enter the same PIN to confirm'
        : 'Choose a 4-digit PIN for quick access';
  }

  void _onKey(String digit) {
    if (_isLocked) return;
    if (_pin.length >= widget.pinLength) return;
    setState(() {
      _pin  += digit;
      _error = null;
    });
    HapticFeedback.lightImpact();
    if (_pin.length == widget.pinLength) {
      _onPinComplete();
    }
  }

  void _onDelete() {
    if (_pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
    HapticFeedback.selectionClick();
  }

  Future<void> _onPinComplete() async {
    if (widget.mode == PinMode.verify) {
      await _verifyPin();
      return;
    }
    if (!_confirming) {
      setState(() {
        _confirmPin = _pin;
        _pin        = '';
        _confirming = true;
      });
      return;
    }
    if (_pin == _confirmPin) {
      await _setupPin();
    } else {
      _shake("PINs don't match. Start again.");
      setState(() {
        _confirming = false;
        _confirmPin = '';
      });
    }
  }

  Future<void> _verifyPin() async {
    try {
      final ok = await PinService.verifyPin(_pin, widget.phone);
      if (!mounted) return;
      if (ok) {
        HapticFeedback.heavyImpact();
        Navigator.pushReplacementNamed(context, '/home');
      } else {
        _shake('Wrong PIN. Try again.');
      }
    } on PinLockedException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLocked = true;
        _lockoutSeconds = e.remainingSeconds;
      });
      _startLockoutCountdown();
      _shake(e.message);
    } on PinException catch (e) {
      if (!mounted) return;
      _shake(e.message);
    } catch (e) {
      if (!mounted) return;
      _shake('Verification failed. Please try again.');
    }
  }

  Future<void> _setupPin() async {
    try {
      await PinService.savePin(_pin, widget.phone);
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      Navigator.pushReplacementNamed(context, '/onboarding');
    } catch (e) {
      if (!mounted) return;
      _shake('Failed to save PIN. Please try again.');
    }
  }

  void _shake(String message) {
    setState(() {
      _error   = message;
      _pin     = '';
      _shaking = true;
    });
    _shakeCtrl.forward(from: 0).then((_) {
      if (mounted) setState(() => _shaking = false);
    });
    HapticFeedback.vibrate();
  }

  // ── Forgot PIN ────────────────────────────────────────────────────
  void _showForgotPinDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext ctx) {
        return AlertDialog(
          backgroundColor: _card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: _amber, size: 22),
              const SizedBox(width: 10),
              Text('Forgot PIN?',
                style: GoogleFonts.poppins(
                  color: Colors.white, fontSize: 17,
                  fontWeight: FontWeight.w600),
              ),
            ],
          ),
          content: Text(
            'We\'ll send an OTP to verify your phone number. '
            'You can then create a new PIN.\n\nPhone: ${widget.phone}',
            style: GoogleFonts.poppins(
              color: Colors.white.withOpacity(0.65),
              fontSize: 13, height: 1.6),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancel',
                style: GoogleFonts.poppins(
                  color: Colors.white.withOpacity(0.5),
                  fontSize: 13, fontWeight: FontWeight.w500)),
            ),
            FilledButton(
              onPressed: _triggerForgotPinFlow,
              style: FilledButton.styleFrom(
                backgroundColor: _blue,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
              ),
              child: Text('Verify with OTP',
                style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontSize: 13, fontWeight: FontWeight.w600)),
            ),
          ],
        );
      },
    );
  }

  Future<void> _triggerForgotPinFlow() async {
    try {
      Navigator.pop(context);
      HapticFeedback.lightImpact();
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kAuthToken);
      await prefs.remove(_kPinSetup);
      debugPrint('✅ PIN & Token cleared for recovery');
      if (!mounted) return;
      Navigator.of(context).pushReplacementNamed('/login');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Redirecting to verification...',
              style: GoogleFonts.poppins(fontSize: 13)),
            backgroundColor: _blue.withOpacity(0.8),
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      _shake('Error starting recovery: $e');
    }
  }

  // ══════════════════════════════════════════════════════════════════
  // BUILD
  // ══════════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 56),

              // ── Logo ─────────────────────────────────────────────
              SizedBox(
                width: 72, height: 72,
                child: Image.asset('assets/images/nviq.png', fit: BoxFit.contain),
              ).animate().fadeIn(duration: 500.ms).scale(
                begin: const Offset(0.85, 0.85),
                end:   const Offset(1.0, 1.0),
                duration: 600.ms, curve: Curves.easeOut,
              ),

              const SizedBox(height: 32),

              // ── Title & Subtitle ──────────────────────────────────
              Text(_title,
                style: GoogleFonts.poppins(
                  color: Colors.white, fontSize: 30,
                  fontWeight: FontWeight.w700, height: 1.2,
                  letterSpacing: -0.5,
                ),
              ).animate().fadeIn(duration: 400.ms),

              const SizedBox(height: 8),

              Text(_subtitle,
                style: GoogleFonts.poppins(
                  color: Colors.white.withOpacity(0.5),
                  fontSize: 13, height: 1.5),
              ).animate().fadeIn(duration: 400.ms, delay: 100.ms),

              const SizedBox(height: 48),

              // ── PIN Dots ──────────────────────────────────────────
              Center(
                child: AnimatedBuilder(
                  animation: _shakeCtrl,
                  builder: (_, child) {
                    final shake = _shaking
                        ? 8 * (0.5 - (_shakeCtrl.value - 0.5).abs()) * 2
                        : 0.0;
                    return Transform.translate(
                      offset: Offset(shake * 10, 0),
                      child: child,
                    );
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(widget.pinLength, (i) {
                      final filled = i < _pin.length;
                      final hasError = _error != null;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        margin: const EdgeInsets.symmetric(horizontal: 10),
                        width: 20, height: 20,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: filled
                              ? (hasError ? _red : _blue)
                              : Colors.white.withOpacity(0.12),
                          boxShadow: filled && !hasError
                              ? [BoxShadow(
                                  color: _blue.withOpacity(0.5),
                                  blurRadius: 14,
                                  spreadRadius: 1)]
                              : null,
                        ),
                      );
                    }),
                  ),
                ),
              ),

              // ── Error message ─────────────────────────────────────
              const SizedBox(height: 16),
              AnimatedOpacity(
                opacity: _error != null ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: Center(
                  child: Text(_error ?? '',
                    style: GoogleFonts.poppins(
                      color: _red, fontSize: 12,
                      fontWeight: FontWeight.w500),
                  ),
                ),
              ),

              // ── Lockout indicator ─────────────────────────────────
              if (_isLocked)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      children: [
                        Icon(Icons.lock_outline_rounded, color: _amber, size: 20),
                        const SizedBox(height: 6),
                        Text('Locked for $_lockoutSeconds seconds',
                          style: GoogleFonts.poppins(
                            color: _amber, fontSize: 12,
                            fontWeight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
                ),

              const Spacer(),

              // ── Numpad ────────────────────────────────────────────
              _numpad(),

              const SizedBox(height: 24),

              // ── Forgot PIN ────────────────────────────────────────
              if (widget.mode == PinMode.verify && !_isLocked)
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: _showForgotPinDialog,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: Colors.white.withOpacity(0.08), width: 1),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.key_rounded,
                            color: Colors.white.withOpacity(0.35), size: 16),
                        const SizedBox(width: 8),
                        Text('Forgot PIN?',
                          style: GoogleFonts.poppins(
                            color: Colors.white.withOpacity(0.35),
                            fontSize: 13, fontWeight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
                ),

              const SizedBox(height: 28),
            ],
          ),
        ),
      ),
    );
  }

  // ── Numpad ────────────────────────────────────────────────────────
  Widget _numpad() {
    final keys = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['', '0', 'del'],
    ];

    return Column(
      children: keys.map((row) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: row.map((key) {
            if (key.isEmpty) return const SizedBox(width: 80);
            if (key == 'del') {
              return _keyButton(
                child: Icon(Icons.backspace_outlined,
                    color: Colors.white.withOpacity(0.7), size: 20),
                onTap: _isLocked ? null : _onDelete,
              );
            }
            return _keyButton(
              child: Text(key,
                style: GoogleFonts.poppins(
                  color: Colors.white, fontSize: 22,
                  fontWeight: FontWeight.w500),
              ),
              onTap: _isLocked ? null : () => _onKey(key),
            );
          }).toList(),
        ),
      )).toList(),
    );
  }

  Widget _keyButton({
    required Widget child,
    required VoidCallback? onTap,
  }) =>
      GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: 80, height: 70,
          decoration: BoxDecoration(
            color: _card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
                color: Colors.white.withOpacity(0.06), width: 1),
          ),
          child: Center(child: child),
        ),
      );
}



