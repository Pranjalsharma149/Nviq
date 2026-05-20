// lib/screens/pin_screen.dart
//
// NVIQ Fleet — PIN Entry Screen (UPDATED WITH FORGOT PIN)
//
// ✅ Features:
//   1. 4-digit PIN entry with smooth animations
//   2. Setup mode (enter twice to confirm) and verify mode
//   3. Rate limiting with 60s lockout after 5 failed attempts
//   4. Countdown timer during lockout
//   5. Haptic feedback on all interactions
//   6. Error handling with visual shake
//   7. Session state management
//   8. ✨ NEW: Forgot PIN functionality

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

  // ── SharedPrefs Keys (Same as LoginScreen) ─────────────────────────
  static const _kUserRegistered       = 'user_registered';
  static const _kPinSetup             = 'pin_setup_complete';
  static const _kUserPhone            = 'user_phone';
  static const _kAuthToken            = 'auth_token';
  static const _kFirstLoginTimestamp  = 'first_login_timestamp';
  static const _kFirebaseUid          = 'firebase_uid';
  static const _kUserName             = 'user_name';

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

  // ══════════════════════════════════════════════════════════════════════════
  // NEW: FORGOT PIN DIALOG & FLOW
  // ══════════════════════════════════════════════════════════════════════════

  /// Show forgot PIN confirmation dialog
  void _showForgotPinDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: _card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: _amber, size: 24),
              const SizedBox(width: 12),
              Text(
                'Forgot PIN?',
                style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          content: Text(
            'We\'ll send you an OTP to verify your phone number. '
            'You can then create a new PIN.\n\n'
            'Your phone number: ${widget.phone}',
            style: GoogleFonts.poppins(
              color: Colors.white.withOpacity(0.7),
              fontSize: 13,
              height: 1.6,
            ),
          ),
          actionsPadding: const EdgeInsets.all(16),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              ),
              child: Text(
                'Cancel',
                style: GoogleFonts.poppins(
                  color: Colors.white.withOpacity(0.6),
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            FilledButton(
              onPressed: _triggerForgotPinFlow,
              style: FilledButton.styleFrom(
                backgroundColor: _blue,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Text(
                'Verify with OTP',
                style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Trigger the forgot PIN flow
  /// This clears the PIN and token, then routes back to LoginScreen
  Future<void> _triggerForgotPinFlow() async {
    try {
      Navigator.pop(context); // Close dialog

      HapticFeedback.lightImpact();

      // ── Clear registration data for PIN/Token reset ──────────────────
      final prefs = await SharedPreferences.getInstance();
      
      // CLEAR these (force new token + PIN):
      await prefs.remove(_kAuthToken);
      await prefs.remove(_kPinSetup);
      
      // KEEP these (for reference during OTP):
      // - _kUserRegistered (still true)
      // - _kUserPhone (pre-filled)
      // - _kFirebaseUid (backend reference)
      // - _kUserName (user info)

      debugPrint('✅ PIN & Token cleared for recovery');

      if (!mounted) return;

      // ── Route back to LoginScreen ──────────────────────────────────
      // LoginScreen will detect:
      // - user_registered = true (still set)
      // - pin_setup_complete = false (we cleared it)
      // - auth_token = null (we cleared it)
      // This makes it show PHONE INPUT and allow OTP flow
      
      Navigator.of(context).pushReplacementNamed('/login');

      // Alternative: If you want to show a snackbar
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Redirecting to verification...',
              style: GoogleFonts.poppins(fontSize: 13),
            ),
            backgroundColor: _blue.withOpacity(0.8),
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }

    } catch (e) {
      if (!mounted) return;
      _shake('Error starting recovery: $e');
      debugPrint('Forgot PIN error: $e');
    }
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

            // ────────────────────────────────────────────────────────────
            // ✨ NEW: Forgot PIN Button (verify mode only)
            // ────────────────────────────────────────────────────────────
            if (widget.mode == PinMode.verify && !_isLocked)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: _showForgotPinDialog,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      side: BorderSide(
                        color: _blue.withOpacity(0.4),
                        width: 1.5,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.key_rounded,
                          color: _blue.withOpacity(0.8),
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Forgot PIN? Recover account',
                          style: GoogleFonts.poppins(
                            color: _blue.withOpacity(0.8),
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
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


// ══════════════════════════════════════════════════════════════════════════════
// INTEGRATION NOTES
// ══════════════════════════════════════════════════════════════════════════════

/*
KEY ADDITIONS TO YOUR EXISTING CODE:
═══════════════════════════════════════════════════════════════════════════════

1. SharedPrefs Keys (added at top of _PinScreenState)
   ├─ Same keys as LoginScreen for consistency
   └─ Used in _triggerForgotPinFlow()

2. _showForgotPinDialog() (NEW FUNCTION)
   ├─ Shows confirmation dialog
   ├─ Explains what will happen
   ├─ Shows user's phone number
   └─ Has Cancel & Verify buttons

3. _triggerForgotPinFlow() (NEW FUNCTION)
   ├─ Clears: _kAuthToken & _kPinSetup
   ├─ Keeps: _kUserRegistered, _kUserPhone, etc.
   ├─ Routes to: /login
   └─ LoginScreen detects this state and shows OTP input

4. Updated build() method
   ├─ Added conditional widget in recovery section
   ├─ Shows "Forgot PIN?" button in verify mode (when not locked)
   ├─ Replaced old recovery navigation with new dialog

5. All other functionality UNCHANGED
   ├─ PIN entry logic same
   ├─ Verification same
   ├─ Setup mode same
   ├─ Lockout same
   └─ Haptic feedback same


HOW IT WORKS:
═══════════════════════════════════════════════════════════════════════════════

User Flow (Forgot PIN):
1. User on PIN verify screen
2. Taps "Forgot PIN? Recover account" button
3. Dialog appears explaining OTP verification
4. User taps "Verify with OTP"
5. _triggerForgotPinFlow() called:
   ├─ Clears _kAuthToken
   ├─ Clears _kPinSetup (but keeps registered flag)
   ├─ Shows snackbar "Redirecting to verification..."
   ├─ Routes to /login with pushReplacementNamed
6. LoginScreen._checkAuthStatus() detects:
   ├─ user_registered = true (still set!)
   ├─ pin_setup_complete = false (cleared!)
   ├─ auth_token = null (cleared!)
   └─ Shows: PHONE INPUT screen (for OTP)
7. User enters phone → OTP → PIN setup → Dashboard
8. New PIN saved successfully


ROUTE REQUIREMENTS:
═══════════════════════════════════════════════════════════════════════════════

Your router must have these routes:
1. '/login' → LoginScreen()     [pushed when forgot PIN]
2. '/home' → DashboardScreen()  [pushed on successful PIN]

If using MaterialApp with named routes:

MaterialApp(
  routes: {
    '/login': (context) => const LoginScreen(),
    '/pin': (context) {
      final args = ModalRoute.of(context)!.settings.arguments as Map?;
      return PinScreen(
        mode: args?['mode'] ?? PinMode.verify,
        phone: args?['phone'] ?? '+91',
      );
    },
    '/home': (context) => const DashboardScreen(),
  },
)

If using GoRouter:

final router = GoRouter(
  routes: [
    GoRoute(
      path: '/login',
      builder: (context, state) => const LoginScreen(),
    ),
    GoRoute(
      path: '/pin',
      builder: (context, state) {
        final args = state.extra as Map?;
        return PinScreen(
          mode: args?['mode'] ?? PinMode.verify,
          phone: args?['phone'] ?? '+91',
        );
      },
    ),
    GoRoute(
      path: '/home',
      builder: (context, state) => const DashboardScreen(),
    ),
  ],
)


TESTING FORGOT PIN FLOW:
═══════════════════════════════════════════════════════════════════════════════

1. Fresh install → OTP → PIN setup → Dashboard ✓

2. Reopen app → PIN verify screen ✓

3. Tap "Forgot PIN? Recover account" ✓
   └─ Dialog should appear

4. Tap "Verify with OTP" ✓
   └─ Dialog closes
   └─ Snackbar shows "Redirecting..."
   └─ Routes to LoginScreen
   └─ Should show PHONE INPUT (not PIN input!)

5. Enter phone → Tap "Send OTP" ✓
   └─ Should show OTP input boxes

6. Enter OTP ✓
   └─ After verification, should show PIN SETUP (not PIN VERIFY!)
   └─ Because pin_setup_complete was cleared

7. Create new PIN ✓
   └─ Confirm new PIN
   └─ Routed to Dashboard

8. Verify new PIN works ✓
   └─ Close app
   └─ Reopen
   └─ Should show PIN input (not OTP)
   └─ Enter new PIN → Dashboard


DEBUGGING:
═══════════════════════════════════════════════════════════════════════════════

If "Forgot PIN" button not appearing:
  - Check: widget.mode == PinMode.verify
  - Check: !_isLocked condition
  - Check: build() includes the button widget

If forgot PIN doesn't route correctly:
  - Verify route '/login' exists in router
  - Check pushReplacementNamed vs push
  - Check LoginScreen imports correct

If OTP doesn't appear after forgot PIN:
  - Check: _kAuthToken was removed from SharedPrefs
  - Check: _kPinSetup was removed from SharedPrefs
  - Check: _kUserRegistered is still true
  - Check: LoginScreen._checkAuthStatus() logic

If PIN setup doesn't appear after OTP:
  - Check: _verifyOtp() correctly detects first-time
  - Check: isFirstTime = !prefs.getBool(_kPinSetup) line
  - Check: Routes to PinScreen(mode: PinMode.setup)


CUSTOMIZATION:
═══════════════════════════════════════════════════════════════════════════════

Want to change "Forgot PIN?" text?
  └─ Find: "Forgot PIN? Recover account"
  └─ Change text in OutlinedButton or dialog

Want different icon?
  └─ Find: Icons.key_rounded
  └─ Change to: Icons.lock_open_rounded, Icons.help_rounded, etc.

Want to skip dialog confirmation?
  └─ Remove _showForgotPinDialog()
  └─ Call _triggerForgotPinFlow() directly from button

Want different route after forgot PIN?
  └─ Find: Navigator.of(context).pushReplacementNamed('/login')
  └─ Change '/login' to your route

*/