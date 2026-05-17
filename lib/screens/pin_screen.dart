// lib/screens/pin_screen.dart
//
// NVIQ Fleet — PIN Entry Screen
//
// ✅ Features:
//   1. 4-digit PIN entry with smooth animations
//   2. Setup mode (enter twice to confirm) and verify mode
//   3. Rate limiting with 60s lockout after 5 failed attempts
//   4. Countdown timer during lockout
//   5. Haptic feedback on all interactions
//   6. Error handling with visual shake
//   7. Session state management

import 'dart:async';  // ✅ IMPORTANT: Required for Timer

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';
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

  static const _bg    = Color(0xff08080c);
  static const _card  = Color(0xff111827);
  static const _blue  = Color(0xff3b82f6);
  static const _green = Color(0xff10b981);
  static const _red   = Color(0xffef4444);
  static const _amber = Color(0xfff59e0b);

  String  _pin        = '';
  String  _confirmPin = ''; // Only used in setup mode
  bool    _confirming = false; // Second entry in setup
  String? _error;
  bool    _shaking    = false;
  bool    _isLocked   = false; // Rate limit lockout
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

  /// Check if PIN is currently locked due to failed attempts.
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

  /// Start countdown timer for lockout.
  void _startLockoutCountdown() {
    _lockoutTimer?.cancel();
    _lockoutTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      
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
    if (widget.mode == PinMode.verify) return 'Enter Your PIN';
    return _confirming ? 'Confirm PIN' : 'Set Your PIN';
  }

  String get _subtitle {
    if (widget.mode == PinMode.verify)
      return 'Use your PIN to access NVIQ';
    return _confirming
        ? 'Enter the same PIN again'
        : 'Choose a 4-digit PIN for quick login';
  }

  void _onKey(String digit) {
    if (_isLocked) return; // Prevent input during lockout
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

    // Setup mode
    if (!_confirming) {
      setState(() {
        _confirmPin = _pin;
        _pin        = '';
        _confirming = true;
      });
      return;
    }

    // Confirming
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

  /// Verify the entered PIN against stored hash.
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

  /// Save the new PIN to secure storage.
  Future<void> _setupPin() async {
    try {
      await PinService.savePin(_pin, widget.phone);
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      Navigator.pushReplacementNamed(context, '/home');
    } catch (e) {
      if (!mounted) return;
      _shake('Failed to save PIN. Please try again.');
    }
  }

  void _shake(String message) {
    setState(() { 
      _error = message; 
      _pin = ''; 
      _shaking = true; 
    });
    _shakeCtrl.forward(from: 0).then((_) {
      if (mounted) setState(() => _shaking = false);
    });
    HapticFeedback.vibrate();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 60),

            // Title
            Text(_title,
              style: GoogleFonts.poppins(
                color: Colors.white, fontSize: 26,
                fontWeight: FontWeight.w700),
            ).animate().fadeIn(duration: 400.ms),

            const SizedBox(height: 8),

            Text(_subtitle,
              style: GoogleFonts.poppins(
                color: Colors.white.withOpacity(0.5), fontSize: 13),
              textAlign: TextAlign.center,
            ).animate().fadeIn(duration: 400.ms, delay: 100.ms),

            const SizedBox(height: 56),

            // PIN dots with shake animation
            AnimatedBuilder(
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
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(widget.pinLength, (i) {
                  final filled = i < _pin.length;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    margin: const EdgeInsets.symmetric(horizontal: 10),
                    width: 18, height: 18,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: filled
                          ? (_error != null ? _red : _blue)
                          : Colors.white.withOpacity(0.15),
                      boxShadow: filled && _error == null
                          ? [BoxShadow(
                              color: _blue.withOpacity(0.4),
                              blurRadius: 10)]
                          : null,
                    ),
                  );
                }),
              ),
            ),

            const SizedBox(height: 20),

            // Error message
            AnimatedOpacity(
              opacity: _error != null ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: Text(
                _error ?? '',
                style: GoogleFonts.poppins(
                  color: _red, fontSize: 13),
              ),
            ),

            const SizedBox(height: 20),

            // Lockout countdown
            if (_isLocked)
              AnimatedOpacity(
                opacity: _isLocked ? 1 : 0,
                duration: const Duration(milliseconds: 300),
                child: Column(
                  children: [
                    Icon(Icons.lock_outline_rounded,
                        color: _amber, size: 24),
                    const SizedBox(height: 8),
                    Text(
                      'Locked for $_lockoutSeconds seconds',
                      style: GoogleFonts.poppins(
                        color: _amber,
                        fontSize: 13,
                        fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(height: 20),
                  ],
                ),
              ),

            const Spacer(),

            // Numpad
            _numpad(),

            const SizedBox(height: 20),

            // Recover Account (verify mode only)
            if (widget.mode == PinMode.verify && !_isLocked)
              TextButton(
                onPressed: () => Navigator.pushNamed(context, '/recovery'),
                child: Text(
                  'Forgot PIN? Recover account',
                  style: GoogleFonts.poppins(
                    color: _blue.withOpacity(0.7), fontSize: 13),
                ),
              ),

            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  Widget _numpad() {
    final keys = [
      ['1','2','3'],
      ['4','5','6'],
      ['7','8','9'],
      ['', '0', 'del'],
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 48),
      child: Column(
        children: keys.map((row) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: row.map((key) {
              if (key.isEmpty) return const SizedBox(width: 72);
              if (key == 'del') {
                return _keyButton(
                  child: const Icon(Icons.backspace_outlined,
                      color: Colors.white70, size: 22),
                  onTap: _isLocked ? null : _onDelete,
                );
              }
              return _keyButton(
                child: Text(key,
                  style: GoogleFonts.poppins(
                    color: Colors.white, fontSize: 24,
                    fontWeight: FontWeight.w500),
                ),
                onTap: _isLocked ? null : () => _onKey(key),
              );
            }).toList(),
          ),
        )).toList(),
      ),
    );
  }

  Widget _keyButton({
    required Widget child,
    required VoidCallback? onTap,
  }) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: 72, height: 72,
      decoration: BoxDecoration(
        color: _card,
        shape: BoxShape.circle,
        border: Border.all(
            color: Colors.white.withOpacity(0.07), width: 1),
      ),
      child: Center(child: child),
    ),
  );
}