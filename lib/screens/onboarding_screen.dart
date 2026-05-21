// lib/screens/onboarding_screen.dart
//
// NVIQ Fleet — 3-Step Onboarding with backend integration
// Shown once after first-time PIN setup, before the main app.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_service.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  static const _kOnboardingDone = 'onboarding_complete';

  // ── Palette ────────────────────────────────────────────────────────────
  static const _bg   = Color(0xff04060f);
  static const _card = Color(0xff0d1421);
  static const _blue = Color(0xff3b82f6);

  // ── Page state ─────────────────────────────────────────────────────────
  final _pageCtrl = PageController();
  int  _step      = 0;
  bool _loading   = false;
  bool _initing   = true;

  // ── Step 1: Profile fields ─────────────────────────────────────────────
  final _firstCtrl   = TextEditingController();
  final _lastCtrl    = TextEditingController();
  final _emailCtrl   = TextEditingController();
  final _companyCtrl = TextEditingController();
  String? _selectedRole;

  static const _roles = [
    'Fleet manager',
    'Dispatcher',
    'Operations',
    'Owner',
    'Driver',
  ];

  static const _roleApiValues = {
    'Fleet manager': 'fleet_manager',
    'Dispatcher':    'dispatcher',
    'Operations':    'operations',
    'Owner':         'owner',
    'Driver':        'driver',
  };

  static const _roleDisplayValues = {
    'fleet_manager': 'Fleet manager',
    'dispatcher':    'Dispatcher',
    'operations':    'Operations',
    'owner':         'Owner',
    'driver':        'Driver',
    'admin':         'Fleet manager',
    'supervisor':    'Fleet manager',
  };

  // ── Step 2: Fleet info ─────────────────────────────────────────────────
  String? _fleetSize;
  final Set<String> _vehicleTypes = {};

  static const _fleetSizes = [
    ('1–5',    'Small ops'),
    ('6–25',   'Growing'),
    ('26–100', 'Mid-size'),
    ('100+',   'Enterprise'),
  ];

  static const _vehicleOptions = [
    'Vans', 'Trucks', 'Cars', 'Trailers', 'Bikes', 'Heavy',
  ];

  @override
  void initState() {
    super.initState();
    _loadOnboardingStatus();
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    _firstCtrl.dispose();
    _lastCtrl.dispose();
    _emailCtrl.dispose();
    _companyCtrl.dispose();
    super.dispose();
  }

  // ── Load status from backend to pre-fill fields ────────────────────────
  Future<void> _loadOnboardingStatus() async {
    try {
      final data = await ApiService().fetchOnboardingStatus();
      if (!mounted || data.isEmpty) return;

      // If already complete, skip to home
      if (data['onboardingComplete'] == true) {
        await _markDoneLocally();
        if (mounted) Navigator.pushReplacementNamed(context, '/home');
        return;
      }

      setState(() {
        if (data['firstName'] != null) _firstCtrl.text = data['firstName'] as String;
        if (data['lastName']  != null) _lastCtrl.text  = data['lastName']  as String;
        if (data['email']     != null) _emailCtrl.text = data['email']     as String;
        if (data['company']   != null) _companyCtrl.text = data['company'] as String;
        if (data['role']      != null) {
          _selectedRole = _roleDisplayValues[data['role']] ?? 'Fleet manager';
        }
        if (data['fleetSize']    != null) _fleetSize = data['fleetSize'] as String;
        if (data['vehicleTypes'] is List) {
          _vehicleTypes.addAll((data['vehicleTypes'] as List).map((e) => e.toString()));
        }

        // Resume from last completed step
        final step = (data['onboardingStep'] as num?)?.toInt() ?? 0;
        if (step >= 1) {
          _step = step.clamp(0, 2);
          if (_step > 0) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _pageCtrl.jumpToPage(_step);
            });
          }
        }
      });
    } catch (e) {
      debugPrint('loadOnboardingStatus: ❌ $e');
    } finally {
      if (mounted) setState(() => _initing = false);
    }
  }

  // ── Navigation helpers ─────────────────────────────────────────────────
  void _back() {
    HapticFeedback.selectionClick();
    if (_step > 0) {
      _pageCtrl.previousPage(duration: const Duration(milliseconds: 350), curve: Curves.easeInOut);
    }
  }

  void _skip() => _finish(skipApi: true);

  Future<void> _finish({bool skipApi = false}) async {
    if (!skipApi) {
      await ApiService().completeOnboarding();
    } else {
      ApiService().completeOnboarding(); // fire-and-forget
    }
    await _markDoneLocally();
    if (!mounted) return;
    Navigator.pushReplacementNamed(context, '/home');
  }

  Future<void> _markDoneLocally() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kOnboardingDone, true);
  }

  // ── Step 1 Submit ──────────────────────────────────────────────────────
  Future<void> _submitStep1() async {
    HapticFeedback.lightImpact();

    final first   = _firstCtrl.text.trim();
    final last    = _lastCtrl.text.trim();
    final email   = _emailCtrl.text.trim();
    final company = _companyCtrl.text.trim();
    final role    = _selectedRole;

    if (first.isEmpty || last.isEmpty || email.isEmpty || company.isEmpty || role == null) {
      _showSnack('Please fill in all fields to continue', isError: true);
      return;
    }
    if (!email.contains('@')) {
      _showSnack('Please enter a valid email address', isError: true);
      return;
    }

    setState(() => _loading = true);
    try {
      await ApiService().saveOnboardingStep1(
        firstName: first,
        lastName:  last,
        email:     email,
        company:   company,
        role:      _roleApiValues[role] ?? 'fleet_manager',
      );
      _goNext();
    } on ApiException catch (e) {
      _showSnack(e.message, isError: true);
    } catch (_) {
      _showSnack('Could not connect to server. Your info is saved locally.', isError: false);
      _goNext();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── Step 2 Submit ──────────────────────────────────────────────────────
  Future<void> _submitStep2() async {
    HapticFeedback.lightImpact();

    if (_fleetSize == null || _vehicleTypes.isEmpty) {
      _showSnack('Please select fleet size and at least one vehicle type', isError: true);
      return;
    }

    setState(() => _loading = true);
    try {
      await ApiService().saveOnboardingStep2(
        fleetSize:    _fleetSize!,
        vehicleTypes: _vehicleTypes.toList(),
      );
      _goNext();
    } on ApiException catch (e) {
      _showSnack(e.message, isError: true);
    } catch (_) {
      _showSnack('Could not reach server. Continuing anyway.', isError: false);
      _goNext();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _goNext() {
    if (_step < 2) {
      _pageCtrl.nextPage(duration: const Duration(milliseconds: 350), curve: Curves.easeInOut);
    }
  }

  void _showSnack(String msg, {bool isError = true}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Row(children: [
        Icon(isError ? Icons.error_outline : Icons.info_outline, color: Colors.white, size: 17),
        const SizedBox(width: 10),
        Expanded(child: Text(msg, style: GoogleFonts.poppins(color: Colors.white, fontSize: 13))),
      ]),
      backgroundColor: isError ? Colors.red.shade700 : const Color(0xff3b82f6),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  // ── Build ───────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    if (_initing) {
      return const Scaffold(
        backgroundColor: Color(0xff04060f),
        body: Center(child: CircularProgressIndicator(color: Color(0xff3b82f6))),
      );
    }

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Column(
          children: [
            _topBar(),
            _progressBar(),
            Expanded(
              child: PageView(
                controller: _pageCtrl,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (i) => setState(() => _step = i),
                children: [
                  _step1(),
                  _step2(),
                  _step3(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Top navigation bar ─────────────────────────────────────────────────
  Widget _topBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          GestureDetector(
            onTap: _step > 0 ? _back : null,
            child: Container(
              width: 36, height: 36,
              decoration: BoxDecoration(
                color: _step > 0 ? Colors.white.withOpacity(0.08) : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.chevron_left_rounded,
                color: _step > 0 ? Colors.white.withOpacity(0.7) : Colors.transparent,
                size: 22,
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: Text(
                'STEP ${_step + 1} / 3',
                style: GoogleFonts.poppins(
                  color: Colors.white.withOpacity(0.5),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.5,
                ),
              ),
            ),
          ),
          TextButton(
            onPressed: _loading ? null : _skip,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              'Skip',
              style: GoogleFonts.poppins(color: _blue, fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  // ── Progress bar ───────────────────────────────────────────────────────
  Widget _progressBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(
          value: (_step + 1) / 3,
          backgroundColor: Colors.white.withOpacity(0.08),
          valueColor: const AlwaysStoppedAnimation<Color>(_blue),
          minHeight: 3,
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════
  // STEP 1 — Tell us about you
  // ══════════════════════════════════════════════════════════════════════
  Widget _step1() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Tell us about you',
            style: GoogleFonts.poppins(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700, height: 1.2)),
          const SizedBox(height: 6),
          Text(
            'Helps us set up your dashboard. You can skip and finish later.',
            style: GoogleFonts.poppins(color: Colors.white.withOpacity(0.45), fontSize: 13, height: 1.5)),
          const SizedBox(height: 28),
          Row(children: [
            Expanded(child: _field('FIRST NAME', _firstCtrl, 'Samuel')),
            const SizedBox(width: 12),
            Expanded(child: _field('LAST NAME', _lastCtrl, 'Okafor')),
          ]),
          const SizedBox(height: 16),
          _field('EMAIL', _emailCtrl, 'sam@northwind.co', keyboardType: TextInputType.emailAddress),
          const SizedBox(height: 16),
          _field('COMPANY', _companyCtrl, 'Northwind Logistics'),
          const SizedBox(height: 24),
          Text('YOUR ROLE',
            style: GoogleFonts.poppins(
              color: Colors.white.withOpacity(0.45), fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1.2)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: _roles.map((r) {
              final selected = _selectedRole == r;
              return GestureDetector(
                onTap: () { HapticFeedback.selectionClick(); setState(() => _selectedRole = r); },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: selected ? _blue.withOpacity(0.15) : Colors.white.withOpacity(0.05),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: selected ? _blue : Colors.white.withOpacity(0.12), width: 1.5),
                  ),
                  child: Text(r, style: GoogleFonts.poppins(
                    color: selected ? _blue : Colors.white.withOpacity(0.7),
                    fontSize: 13, fontWeight: FontWeight.w500)),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 36),
          _primaryButton('Continue', Icons.arrow_forward_rounded, _loading ? null : _submitStep1),
          const SizedBox(height: 16),
          _skipForNow(),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════
  // STEP 2 — Your fleet
  // ══════════════════════════════════════════════════════════════════════
  Widget _step2() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Your fleet',
            style: GoogleFonts.poppins(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700, height: 1.2)),
          const SizedBox(height: 6),
          Text(
            'You can always change this later in Settings.',
            style: GoogleFonts.poppins(color: Colors.white.withOpacity(0.45), fontSize: 13, height: 1.5)),
          const SizedBox(height: 28),
          Text('FLEET SIZE',
            style: GoogleFonts.poppins(
              color: Colors.white.withOpacity(0.45), fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1.2)),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 2.0,
            children: _fleetSizes.map(((String size, String label) pair) {
              final selected = _fleetSize == pair.$1;
              return GestureDetector(
                onTap: () { HapticFeedback.selectionClick(); setState(() => _fleetSize = pair.$1); },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: selected ? _blue.withOpacity(0.12) : _card,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: selected ? _blue : Colors.white.withOpacity(0.08), width: 1.5),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(pair.$1, style: GoogleFonts.poppins(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
                      Text(pair.$2, style: GoogleFonts.poppins(color: Colors.white.withOpacity(0.45), fontSize: 12)),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 24),
          Text('VEHICLE TYPES',
            style: GoogleFonts.poppins(
              color: Colors.white.withOpacity(0.45), fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1.2)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: _vehicleOptions.map((v) {
              final selected = _vehicleTypes.contains(v);
              return GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() { if (selected) { _vehicleTypes.remove(v); } else { _vehicleTypes.add(v); } });
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: selected ? _blue.withOpacity(0.15) : Colors.white.withOpacity(0.05),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: selected ? _blue : Colors.white.withOpacity(0.12), width: 1.5),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (selected) ...[
                        Icon(Icons.check_rounded, color: _blue, size: 14),
                        const SizedBox(width: 6),
                      ],
                      Text(v, style: GoogleFonts.poppins(
                        color: selected ? _blue : Colors.white.withOpacity(0.7),
                        fontSize: 13, fontWeight: FontWeight.w500)),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 36),
          _primaryButton('Finish setup', null, _loading ? null : _submitStep2),
          const SizedBox(height: 16),
          _skipForNow(),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════
  // STEP 3 — You're all set
  // ══════════════════════════════════════════════════════════════════════
  Widget _step3() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
      child: Column(
        children: [
          Container(
            width: 96, height: 96,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _blue.withOpacity(0.12),
              border: Border.all(color: _blue.withOpacity(0.4), width: 2),
            ),
            child: const Icon(Icons.check_rounded, color: _blue, size: 52),
          ),
          const SizedBox(height: 32),
          Text("You're all set!",
            style: GoogleFonts.poppins(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700),
            textAlign: TextAlign.center),
          const SizedBox(height: 12),
          Text(
            'Your dashboard is ready. Start tracking your fleet in real time.',
            style: GoogleFonts.poppins(color: Colors.white.withOpacity(0.45), fontSize: 14, height: 1.6),
            textAlign: TextAlign.center),
          const SizedBox(height: 40),
          if (_selectedRole != null || _fleetSize != null)
            Wrap(
              spacing: 10, runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                if (_selectedRole != null)
                  _summaryChip(Icons.person_outline_rounded, _selectedRole!),
                if (_fleetSize != null)
                  _summaryChip(Icons.local_shipping_outlined, '$_fleetSize vehicles'),
                if (_vehicleTypes.isNotEmpty)
                  _summaryChip(Icons.directions_car_outlined, _vehicleTypes.take(2).join(', ')),
              ],
            ),
          const Spacer(),
          _primaryButton('Go to Dashboard', Icons.arrow_forward_rounded, _loading ? null : () => _finish()),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  // ── Shared widgets ─────────────────────────────────────────────────────
  Widget _field(
    String label,
    TextEditingController ctrl,
    String hint, {
    TextInputType keyboardType = TextInputType.text,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
          style: GoogleFonts.poppins(
            color: Colors.white.withOpacity(0.45), fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1.2)),
        const SizedBox(height: 6),
        TextFormField(
          controller: ctrl,
          keyboardType: keyboardType,
          style: GoogleFonts.poppins(color: Colors.white, fontSize: 14),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: GoogleFonts.poppins(color: Colors.white.withOpacity(0.25), fontSize: 14),
            filled: true,
            fillColor: _card,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            border:        OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.white.withOpacity(0.08))),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.white.withOpacity(0.08))),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _blue, width: 1.5)),
          ),
        ),
      ],
    );
  }

  Widget _primaryButton(String label, IconData? icon, VoidCallback? onTap) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: _blue,
          disabledBackgroundColor: _blue.withOpacity(0.5),
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        child: _loading
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(label, style: GoogleFonts.poppins(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
                  if (icon != null) ...[const SizedBox(width: 8), Icon(icon, color: Colors.white, size: 18)],
                ],
              ),
      ),
    );
  }

  Widget _skipForNow() {
    return Center(
      child: TextButton(
        onPressed: _loading ? null : _skip,
        child: Text('Skip for now',
          style: GoogleFonts.poppins(color: Colors.white.withOpacity(0.35), fontSize: 13, fontWeight: FontWeight.w500)),
      ),
    );
  }

  Widget _summaryChip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white.withOpacity(0.45), size: 14),
          const SizedBox(width: 6),
          Text(label,
            style: GoogleFonts.poppins(color: Colors.white.withOpacity(0.6), fontSize: 12, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}
