// lib/screens/support_screen.dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../config/server_config.dart';
import '../providers/app_settings_provider.dart';
import 'alerts_screen.dart'; // ← import AlertsScreen

// ── Support Contact ───────────────────────────────────────────────────────────
const _kSupportPhone        = '7419400817';
const _kSupportPhoneDisplay = '+91 74194 00817';
const _kSupportEmail        = 'nviqbharat@gmail.com';
const _kCompanyName         = 'NVIQ Bharat';
const _kWhatsAppNumber      = '917419400817';

// ── Fixed Brand Accents (theme-independent) ───────────────────────────────────
const _accentBlue    = Color(0xff4f8ef7);
const _accentPurple  = Color(0xff7c5ff5);
const _statusGreen   = Color(0xff00e5a0);
const _statusRed     = Color(0xffff4f6a);
const _whatsappGreen = Color(0xff25D366);

// ── Issue Category Model ──────────────────────────────────────────────────────
class IssueCategory {
  final String id;
  final String label;
  final IconData icon;
  final Color color;
  final List<String> subIssues;

  const IssueCategory({
    required this.id,
    required this.label,
    required this.icon,
    required this.color,
    required this.subIssues,
  });
}

// ── Issue Categories Data ─────────────────────────────────────────────────────
final List<IssueCategory> kIssueCategories = [
  IssueCategory(
    id: 'device_health',
    label: 'Device Health',
    icon: Icons.memory_rounded,
    color: const Color(0xff4f8ef7),
    subIssues: [
      'Device not powering on',
      'Device restarting frequently',
      'Device overheating',
      'Hardware damage or physical issue',
      'LED/indicator not working',
      'Device not detected by system',
      'SIM card not recognized',
      'Battery draining fast',
    ],
  ),
  IssueCategory(
    id: 'live_tracking',
    label: 'Live Tracking',
    icon: Icons.gps_fixed_rounded,
    color: const Color(0xff00e5a0),
    subIssues: [
      'Vehicle location not updating',
      'Wrong location shown on map',
      'GPS signal lost or weak',
      'Vehicle shown offline when running',
      'Delayed location updates',
      'Map not loading or rendering',
      'Route history not recording',
      'Speed not showing correctly',
    ],
  ),
  IssueCategory(
    id: 'video_camera',
    label: 'Video & Camera',
    icon: Icons.videocam_rounded,
    color: const Color(0xffff9f43),
    subIssues: [
      'Camera feed not loading',
      'Video quality is poor or blurry',
      'Live video not available',
      'Recorded footage missing',
      'Camera showing black screen',
      'Audio not syncing with video',
      'Dashcam not recording events',
      'Multiple camera view issue',
    ],
  ),
  IssueCategory(
    id: 'connectivity',
    label: 'Connectivity',
    icon: Icons.cell_tower_rounded,
    color: const Color(0xff7c5ff5),
    subIssues: [
      'Device shows offline constantly',
      'Poor network/4G signal',
      'Data not syncing to server',
      'SIM data plan issue',
      'GPRS/LTE connection failing',
      'Server connection timeout',
      'Intermittent connectivity drops',
      'Data usage unusually high',
    ],
  ),
  IssueCategory(
    id: 'app_experience',
    label: 'App Experience',
    icon: Icons.phone_android_rounded,
    color: const Color(0xfffd79a8),
    subIssues: [
      'App crashing or freezing',
      'Slow app performance',
      'App not loading data',
      'Push notifications not received',
      'Dark/light mode issue',
      'UI displaying incorrectly',
      'App consuming too much battery',
      'App update or install issue',
    ],
  ),
  IssueCategory(
    id: 'account_access',
    label: 'Account & Access',
    icon: Icons.manage_accounts_rounded,
    color: const Color(0xff00cec9),
    subIssues: [
      'Cannot log in to account',
      'Forgot password',
      'OTP not received',
      'Account locked or suspended',
      'Wrong permissions for sub-user',
      'Two-factor authentication issue',
      'Email or phone not verified',
      'Account details update required',
    ],
  ),
  IssueCategory(
    id: 'smart_alerts',
    label: 'Smart Alerts',
    icon: Icons.notifications_active_rounded,
    color: const Color(0xffffeaa7),
    subIssues: [
      'Alerts not triggering',
      'Too many false alerts',
      'Overspeed alert not working',
      'Geofence alert not firing',
      'Idle alert misconfigured',
      'Ignition alert issue',
      'SOS alert not received',
      'Alert SMS/email not delivered',
    ],
  ),
  IssueCategory(
    id: 'data_storage',
    label: 'Data & Storage',
    icon: Icons.storage_rounded,
    color: const Color(0xffa29bfe),
    subIssues: [
      'Trip history missing',
      'Data showing incorrect values',
      'Old data not accessible',
      'Export/download not working',
      'Fuel data discrepancy',
      'Distance calculation wrong',
      'Data sync delay from device',
      'Storage limit reached',
    ],
  ),
  IssueCategory(
    id: 'reports_insights',
    label: 'Reports & Insights',
    icon: Icons.bar_chart_rounded,
    color: const Color(0xff55efc4),
    subIssues: [
      'Report not generating',
      'Report data is incorrect',
      'Scheduled report not received',
      'PDF/Excel export failing',
      'Driver behaviour report issue',
      'Fuel report inaccuracy',
      'Mileage report discrepancy',
      'Custom report configuration issue',
    ],
  ),
  IssueCategory(
    id: 'other',
    label: 'Other Support',
    icon: Icons.help_outline_rounded,
    color: const Color(0xff636e72),
    subIssues: [
      'Billing or payment query',
      'Device installation request',
      'New vehicle addition request',
      'Plan upgrade or downgrade',
      'Training or demo request',
      'Bulk fleet management query',
      'API / integration support',
      'Something else',
    ],
  ),
];

// ═══════════════════════════════════════════════════════════════════════════════
// SupportScreen
// ═══════════════════════════════════════════════════════════════════════════════

class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key});
  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen>
    with SingleTickerProviderStateMixin {

  // ── Form ───────────────────────────────────────────────────────────────────
  final _formKey         = GlobalKey<FormState>();
  final _vehicleCtrl     = TextEditingController();
  final _descriptionCtrl = TextEditingController();
  final _nameCtrl        = TextEditingController();
  final _phoneCtrl       = TextEditingController();
  final _scrollCtrl      = ScrollController();

  // ── Issue Selection ────────────────────────────────────────────────────────
  IssueCategory? _selectedCategory;
  String?        _selectedSubIssue;

  // ── State ──────────────────────────────────────────────────────────────────
  bool    _isSubmitting      = false;
  String? _submittedTicketId;
  String? _errorMessage;

  late AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this, duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _vehicleCtrl.dispose();
    _descriptionCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  // ── Back Navigation → always go to AlertsScreen ──────────────────────────
  void _navigateBack() {
    // If there's a previous route in the stack, pop back to it.
    // This preserves the AlertsScreen state (scroll position, tabs, etc.)
    // rather than pushing a brand-new instance on top.
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      // Fallback: no history — push AlertsScreen as a fresh destination.
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const AlertsScreen()),
      );
    }
  }

  // ── Submit Ticket ─────────────────────────────────────────────────────────
  Future<void> _submitTicket() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    if (_selectedCategory == null) {
      _showSnack('Please select an issue category', isError: true);
      return;
    }
    if (_selectedSubIssue == null) {
      _showSnack('Please select a specific issue', isError: true);
      return;
    }

    setState(() {
      _isSubmitting      = true;
      _errorMessage      = null;
      _submittedTicketId = null;
    });

    try {
      final url = Uri.parse('${ServerConfig.serverUrl}/api/support/ticket');

      final response = await http.post(
        url,
        headers: {
          'Content-Type':               'application/json',
          'ngrok-skip-browser-warning': 'true',
        },
        body: jsonEncode({
          'issueCategory':    _selectedCategory!.label,
          'issueSubCategory': _selectedSubIssue,
          'priority':         'Medium',
          'vehicleId':        _vehicleCtrl.text.trim(),
          'description':      _descriptionCtrl.text.trim(),
          'userName':         _nameCtrl.text.trim().isNotEmpty
                                ? _nameCtrl.text.trim()
                                : 'App User',
          'userPhone':        _phoneCtrl.text.trim().isNotEmpty
                                ? _phoneCtrl.text.trim()
                                : null,
          'timestamp':        DateTime.now().toIso8601String(),
        }),
      ).timeout(const Duration(seconds: 60));

      final body = jsonDecode(response.body) as Map<String, dynamic>;

      if ((response.statusCode == 200 || response.statusCode == 201) &&
          body['success'] == true) {
        final ticketId      = (body['ticketId']    ?? 'TKT-${DateTime.now().millisecondsSinceEpoch}') as String;
        final sla           = (body['slaResponse'] ?? '24 hours') as String;
        final waNotified    = body['whatsappSent'] == true;
        final emailNotified = body['emailSent']    == true;

        if (!mounted) return;
        setState(() {
          _submittedTicketId = ticketId;
          _isSubmitting      = false;
        });
        _showSuccessDialog(ticketId, sla, waNotified, emailNotified);
        _clearForm();
      } else {
        throw Exception(body['message'] ?? 'Submission failed (${response.statusCode})');
      }
    } on Exception catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '');
      setState(() { _isSubmitting = false; _errorMessage = msg; });
      _showSnack(msg, isError: true);
    }
  }

  void _clearForm() {
    _vehicleCtrl.clear();
    _descriptionCtrl.clear();
    _nameCtrl.clear();
    _phoneCtrl.clear();
    setState(() {
      _selectedCategory = null;
      _selectedSubIssue = null;
    });
  }

  // ── Contact Actions ───────────────────────────────────────────────────────
  Future<void> _callSupport() async {
    final url = Uri.parse('tel:+91$_kSupportPhone');
    if (await canLaunchUrl(url)) await launchUrl(url);
    else _showSnack('Could not open dialer', isError: true);
  }

  Future<void> _openWhatsApp({String? prefilledMessage}) async {
    final msg = Uri.encodeComponent(prefilledMessage ??
        'Hello NVIQ Bharat Support, I need help with my fleet tracking.');
    final url = Uri.parse('https://wa.me/$_kWhatsAppNumber?text=$msg');
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } else {
      _showSnack('Could not open WhatsApp', isError: true);
    }
  }

  Future<void> _openEmail() async {
    final url = Uri.parse(
        'mailto:$_kSupportEmail?subject=Support%20Request%20—%20NVIQ%20Fleet');
    if (await canLaunchUrl(url)) await launchUrl(url);
    else _showSnack('Could not open email app', isError: true);
  }

  // ── Issue Picker Bottom Sheet ─────────────────────────────────────────────
  void _openIssuePicker(AppColorScheme c) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _IssueCategorySheet(
        selectedCategory: _selectedCategory,
        selectedSubIssue: _selectedSubIssue,
        c: c,
        onSelected: (category, subIssue) {
          setState(() {
            _selectedCategory = category;
            _selectedSubIssue = subIssue;
          });
        },
      ),
    );
  }

  // ── Dialogs ───────────────────────────────────────────────────────────────
  void _showSuccessDialog(
      String ticketId, String sla, bool waNotified, bool emailNotified) {
    final c = AppColors.of(context);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => Dialog(
        backgroundColor: c.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 72, height: 72,
              decoration: BoxDecoration(
                color: _statusGreen.withOpacity(0.15),
                shape: BoxShape.circle,
                border: Border.all(color: _statusGreen.withOpacity(0.4), width: 2),
              ),
              child: const Icon(Icons.check_circle_rounded,
                  color: _statusGreen, size: 40),
            ).animate().scale(duration: 500.ms, curve: Curves.elasticOut),

            const SizedBox(height: 20),
            Text('Ticket Submitted!',
                style: GoogleFonts.rajdhani(
                    color: c.textPrimary, fontSize: 22,
                    fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),

            GestureDetector(
              onTap: () {
                Clipboard.setData(ClipboardData(text: ticketId));
                _showSnack('Ticket ID copied!');
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: _accentBlue.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _accentBlue.withOpacity(0.4)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(ticketId, style: GoogleFonts.orbitron(
                      color: _accentBlue, fontSize: 13,
                      fontWeight: FontWeight.w700)),
                  const SizedBox(width: 8),
                  const Icon(Icons.copy_rounded, color: _accentBlue, size: 14),
                ]),
              ),
            ),

            const SizedBox(height: 16),
            Text('Our team will respond within',
                style: GoogleFonts.rajdhani(color: c.textMuted, fontSize: 13)),
            Text(sla,
                style: GoogleFonts.rajdhani(
                    color: _statusGreen, fontSize: 20,
                    fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),

            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              _notifBadge(icon: Icons.chat_bubble_rounded, label: 'WhatsApp',
                  sent: waNotified, color: _whatsappGreen),
              const SizedBox(width: 10),
              _notifBadge(icon: Icons.email_rounded, label: 'Email',
                  sent: emailNotified, color: _accentBlue),
            ]),

            const SizedBox(height: 20),

            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  _openWhatsApp(
                    prefilledMessage:
                        'Hello NVIQ Bharat, I raised ticket: $ticketId. Please assist me.',
                  );
                },
                icon: const Icon(Icons.chat_bubble_rounded,
                    color: _whatsappGreen, size: 18),
                label: Text('Follow up on WhatsApp',
                    style: GoogleFonts.rajdhani(
                        color: c.textPrimary, fontSize: 14,
                        fontWeight: FontWeight.w700)),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: _whatsappGreen),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),

            const SizedBox(height: 10),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Close',
                  style: GoogleFonts.rajdhani(
                      color: c.textMuted, fontSize: 14)),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _notifBadge({
    required IconData icon,
    required String label,
    required bool sent,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: sent
            ? color.withOpacity(0.12)
            : Colors.grey.withOpacity(0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
            color: sent ? color.withOpacity(0.4) : Colors.grey.withOpacity(0.2)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon,
            color: sent ? color : Colors.grey.withOpacity(0.4), size: 14),
        const SizedBox(width: 4),
        Text(label,
            style: TextStyle(
                color: sent ? color : Colors.grey.withOpacity(0.4),
                fontSize: 11, fontWeight: FontWeight.w700)),
        const SizedBox(width: 4),
        Icon(sent ? Icons.check_circle_rounded : Icons.cancel_rounded,
            color: sent ? color : Colors.grey.withOpacity(0.4), size: 12),
      ]),
    );
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg,
          style: GoogleFonts.rajdhani(
              fontSize: 14, fontWeight: FontWeight.w600)),
      backgroundColor: isError ? _statusRed : _statusGreen,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      duration: Duration(seconds: isError ? 4 : 2),
    ));
  }

  // ── BUILD ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);

    // Intercept Android hardware back button as well
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _navigateBack();
      },
      child: Scaffold(
        backgroundColor: c.bg,
        body: CustomScrollView(
          controller: _scrollCtrl,
          physics: const BouncingScrollPhysics(),
          slivers: [

            // ── APP BAR ─────────────────────────────────────────────────────
            SliverAppBar(
              expandedHeight: 120,
              floating: false,
              pinned: true,
              backgroundColor: c.card,
              surfaceTintColor: Colors.transparent,
              // Disable the default back button so we control it ourselves
              automaticallyImplyLeading: false,
              leading: GestureDetector(
                onTap: _navigateBack, // ← always goes to AlertsScreen
                child: Container(
                  margin: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: c.cardMid,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: c.border),
                  ),
                  child: Icon(Icons.arrow_back_ios_new_rounded,
                      color: c.textPrimary, size: 16),
                ),
              ),
              actions: [
                GestureDetector(
                  onTap: _callSupport,
                  child: Container(
                    margin: const EdgeInsets.fromLTRB(0, 8, 6, 8),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    decoration: BoxDecoration(
                      color: _statusGreen.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(12),
                      border:
                          Border.all(color: _statusGreen.withOpacity(0.4)),
                    ),
                    child: Row(children: [
                      AnimatedBuilder(
                        animation: _pulseCtrl,
                        builder: (_, __) => Container(
                          width: 6, height: 6,
                          decoration: BoxDecoration(
                            color: _statusGreen
                                .withOpacity(0.5 + 0.5 * _pulseCtrl.value),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text('Call Now',
                          style: GoogleFonts.rajdhani(
                              color: _statusGreen,
                              fontSize: 12,
                              fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ),
                GestureDetector(
                  onTap: () => _openWhatsApp(),
                  child: Container(
                    margin: const EdgeInsets.fromLTRB(0, 8, 12, 8),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: _whatsappGreen.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(12),
                      border:
                          Border.all(color: _whatsappGreen.withOpacity(0.4)),
                    ),
                    child: const Icon(Icons.chat_bubble_rounded,
                        color: _whatsappGreen, size: 18),
                  ),
                ),
              ],
              flexibleSpace: FlexibleSpaceBar(
                background: Container(
                  color: c.card,
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 44, 20, 0),
                      child: Row(children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                                colors: [_accentBlue, _accentPurple]),
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: [
                              BoxShadow(
                                  color: _accentBlue.withOpacity(0.3),
                                  blurRadius: 16)
                            ],
                          ),
                          child: const Icon(Icons.support_agent_rounded,
                              color: Colors.white, size: 22),
                        ),
                        const SizedBox(width: 14),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Support Center',
                                style: GoogleFonts.rajdhani(
                                    color: c.textPrimary,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.5)),
                            Text(_kSupportPhoneDisplay,
                                style: GoogleFonts.rajdhani(
                                    color: _accentBlue, fontSize: 13)),
                          ],
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            ),

            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [

                      // ── AGENT STATUS ─────────────────────────────────────
                      _buildAgentStatus(c),
                      const SizedBox(height: 20),

                      // ── QUICK CONTACTS ───────────────────────────────────
                      _buildSectionTitle('Quick Contact', c),
                      const SizedBox(height: 12),
                      _buildQuickContacts(c),
                      const SizedBox(height: 24),

                      // ── TICKET FORM ──────────────────────────────────────
                      _buildSectionTitle('Raise Support Ticket', c),
                      const SizedBox(height: 4),
                      Text(
                          'Our team at $_kSupportEmail will respond immediately.',
                          style: GoogleFonts.rajdhani(
                              color: c.textMuted, fontSize: 12)),
                      const SizedBox(height: 16),

                      if (_errorMessage != null) ...[
                        _buildErrorBanner(c),
                        const SizedBox(height: 12),
                      ],

                      _buildTicketForm(c),
                      const SizedBox(height: 80),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Section Widgets ───────────────────────────────────────────────────────

  Widget _buildSectionTitle(String title, AppColorScheme c) => Text(title,
      style: GoogleFonts.rajdhani(
          color: c.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.5));

  Widget _buildAgentStatus(AppColorScheme c) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _statusGreen.withOpacity(0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _statusGreen.withOpacity(0.3)),
      ),
      child: Row(children: [
        AnimatedBuilder(
          animation: _pulseCtrl,
          builder: (_, __) => Container(
            width: 44, height: 44,
            decoration: BoxDecoration(
              color: _statusGreen
                  .withOpacity(0.10 + 0.05 * _pulseCtrl.value),
              shape: BoxShape.circle,
              border: Border.all(
                color: _statusGreen
                    .withOpacity(0.3 + 0.2 * _pulseCtrl.value),
                width: 2,
              ),
            ),
            child: const Icon(Icons.headset_mic_rounded,
                color: _statusGreen, size: 22),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Support Team Active',
                  style: GoogleFonts.rajdhani(
                      color: _statusGreen,
                      fontSize: 15,
                      fontWeight: FontWeight.w800)),
              Text(
                  '$_kCompanyName · Fastest response guaranteed',
                  style: GoogleFonts.rajdhani(
                      color: c.textMuted, fontSize: 12)),
            ],
          ),
        ),
        GestureDetector(
          onTap: () => _openWhatsApp(),
          child: Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: _whatsappGreen.withOpacity(0.15),
              borderRadius: BorderRadius.circular(10),
              border:
                  Border.all(color: _whatsappGreen.withOpacity(0.4)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.chat_bubble_rounded,
                  color: _whatsappGreen, size: 14),
              const SizedBox(width: 4),
              Text('Chat',
                  style: GoogleFonts.rajdhani(
                      color: _whatsappGreen,
                      fontSize: 12,
                      fontWeight: FontWeight.w800)),
            ]),
          ),
        ),
      ]),
    ).animate().fadeIn(duration: 400.ms).slideY(begin: 0.1);
  }

  Widget _buildQuickContacts(AppColorScheme c) {
    final contacts = [
      {
        'icon':  Icons.phone_rounded,
        'label': 'Call Us',
        'sub':   _kSupportPhoneDisplay,
        'color': _statusGreen,
        'onTap': _callSupport,
      },
      {
        'icon':  Icons.chat_bubble_rounded,
        'label': 'WhatsApp',
        'sub':   'Instant Reply',
        'color': _whatsappGreen,
        'onTap': () => _openWhatsApp(),
      },
      {
        'icon':  Icons.email_rounded,
        'label': 'Email Us',
        'sub':   _kSupportEmail,
        'color': _accentBlue,
        'onTap': _openEmail,
      },
    ];

    return Row(
      children: contacts.map((contact) {
        final color  = contact['color'] as Color;
        final isLast = contact == contacts.last;
        return Expanded(
          child: GestureDetector(
            onTap: contact['onTap'] as VoidCallback,
            child: Container(
              margin: EdgeInsets.only(right: isLast ? 0 : 10),
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
              decoration: BoxDecoration(
                color: color.withOpacity(0.08),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: color.withOpacity(0.3)),
              ),
              child: Column(children: [
                Icon(contact['icon'] as IconData, color: color, size: 26),
                const SizedBox(height: 8),
                Text(contact['label'] as String,
                    style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700),
                    textAlign: TextAlign.center),
                const SizedBox(height: 2),
                Text(contact['sub'] as String,
                    style: TextStyle(color: c.textMuted, fontSize: 9),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ]),
            ),
          ),
        );
      }).toList(),
    ).animate().fadeIn(delay: 150.ms);
  }

  Widget _buildErrorBanner(AppColorScheme c) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _statusRed.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _statusRed.withOpacity(0.3)),
      ),
      child: Row(children: [
        const Icon(Icons.error_outline_rounded,
            color: _statusRed, size: 18),
        const SizedBox(width: 8),
        Expanded(
            child: Text(_errorMessage!,
                style: GoogleFonts.rajdhani(
                    color: _statusRed, fontSize: 13))),
        GestureDetector(
          onTap: () => setState(() => _errorMessage = null),
          child: const Icon(Icons.close_rounded,
              color: _statusRed, size: 16),
        ),
      ]),
    );
  }

  Widget _buildTicketForm(AppColorScheme c) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: c.border),
      ),
      child: Column(children: [

        // Name
        _field(ctrl: _nameCtrl, label: 'Your Name (optional)',
            icon: Icons.person_rounded, c: c),
        const SizedBox(height: 16),

        // Phone
        _field(
          ctrl: _phoneCtrl,
          label: 'Your Phone (optional)',
          icon: Icons.phone_rounded,
          c: c,
          keyboardType: TextInputType.phone,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        const SizedBox(height: 16),

        // ── ISSUE CATEGORY PICKER ─────────────────────────────────────
        _buildIssueCategoryPicker(c),
        const SizedBox(height: 16),

        // Vehicle ID
        _field(
          ctrl: _vehicleCtrl,
          label: 'Vehicle ID / Registration *',
          icon: Icons.directions_car_rounded,
          c: c,
          validator: (v) =>
              (v == null || v.trim().isEmpty)
                  ? 'Please enter Vehicle ID or Registration'
                  : null,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9\- ]'))
          ],
        ),
        const SizedBox(height: 16),

        // Description
        _field(
          ctrl: _descriptionCtrl,
          label: 'Describe your issue in detail *',
          icon: Icons.description_rounded,
          c: c,
          maxLines: 5,
          validator: (v) {
            if (v == null || v.trim().isEmpty)
              return 'Please describe your issue';
            if (v.trim().length < 10)
              return 'Please provide more detail (min 10 chars)';
            return null;
          },
        ),
        const SizedBox(height: 24),

        // Submit Button
        SizedBox(
          width: double.infinity,
          height: 56,
          child: ElevatedButton(
            onPressed: _isSubmitting ? null : _submitTicket,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.transparent,
              shadowColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              padding: EdgeInsets.zero,
            ),
            child: Ink(
              decoration: BoxDecoration(
                gradient: _isSubmitting
                    ? null
                    : const LinearGradient(
                        colors: [_accentBlue, _accentPurple]),
                color: _isSubmitting ? c.cardMid : null,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Center(
                child: _isSubmitting
                    ? Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                              width: 18, height: 18,
                              child: CircularProgressIndicator(
                                  color: c.textMuted, strokeWidth: 2)),
                          const SizedBox(width: 12),
                          Text('Submitting…',
                              style: GoogleFonts.rajdhani(
                                  color: c.textMuted,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700)),
                        ],
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.send_rounded,
                              color: Colors.white, size: 20),
                          const SizedBox(width: 10),
                          Text('SUBMIT TICKET',
                              style: GoogleFonts.rajdhani(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1)),
                        ],
                      ),
              ),
            ),
          ),
        ),

        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.info_outline_rounded, color: c.textMuted, size: 13),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
                'Or reach us directly at $_kSupportPhoneDisplay',
                style: GoogleFonts.rajdhani(
                    color: c.textMuted, fontSize: 11),
                textAlign: TextAlign.center),
          ),
        ]),
      ]),
    ).animate().fadeIn(delay: 300.ms).slideY(begin: 0.1);
  }

  // ── Issue Category Picker Widget ──────────────────────────────────────────
  Widget _buildIssueCategoryPicker(AppColorScheme c) {
    final hasCategory = _selectedCategory != null;
    final hasSubIssue = _selectedSubIssue != null;

    return GestureDetector(
      onTap: () => _openIssuePicker(c),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [

          // Category Row
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              color: c.cardMid,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: hasCategory
                    ? _selectedCategory!.color.withOpacity(0.5)
                    : c.border,
              ),
            ),
            child: Row(children: [
              Container(
                width: 36, height: 36,
                decoration: BoxDecoration(
                  color: hasCategory
                      ? _selectedCategory!.color.withOpacity(0.15)
                      : c.cardMid,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  hasCategory
                      ? _selectedCategory!.icon
                      : Icons.category_rounded,
                  color: hasCategory
                      ? _selectedCategory!.color
                      : c.textMuted,
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Issue Category *',
                        style: TextStyle(
                            color: c.textMuted, fontSize: 11)),
                    const SizedBox(height: 2),
                    Text(
                      hasCategory
                          ? _selectedCategory!.label
                          : 'Select a category',
                      style: TextStyle(
                        color: hasCategory
                            ? c.textPrimary
                            : c.textMuted,
                        fontSize: 14,
                        fontWeight: hasCategory
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.expand_more_rounded,
                  color: hasCategory
                      ? _selectedCategory!.color
                      : c.textMuted,
                  size: 22),
            ]),
          ),

          // Sub-issue chip (shown after category selected)
          if (hasCategory) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: _selectedCategory!.color.withOpacity(0.06),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: hasSubIssue
                      ? _selectedCategory!.color.withOpacity(0.5)
                      : c.border,
                ),
              ),
              child: Row(children: [
                Icon(
                  hasSubIssue
                      ? Icons.check_circle_rounded
                      : Icons.subdirectory_arrow_right_rounded,
                  color: hasSubIssue
                      ? _selectedCategory!.color
                      : c.textMuted,
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    hasSubIssue
                        ? _selectedSubIssue!
                        : 'Tap to choose specific issue',
                    style: TextStyle(
                      color: hasSubIssue ? c.textPrimary : c.textMuted,
                      fontSize: 13,
                      fontWeight: hasSubIssue
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                ),
                if (hasSubIssue)
                  GestureDetector(
                    onTap: () =>
                        setState(() => _selectedSubIssue = null),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(Icons.close_rounded,
                          color: c.textMuted, size: 14),
                    ),
                  ),
              ]),
            ),
          ],
        ],
      ),
    );
  }

  // ── Field Helper ──────────────────────────────────────────────────────────
  Widget _field({
    required TextEditingController ctrl,
    required String label,
    required IconData icon,
    required AppColorScheme c,
    int maxLines = 1,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: ctrl,
      maxLines: maxLines,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      validator: validator,
      style: TextStyle(color: c.textPrimary, fontSize: 14),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: c.textMuted, fontSize: 13),
        prefixIcon: Icon(icon,
            color: _accentBlue.withOpacity(0.7), size: 20),
        filled: true,
        fillColor: c.cardMid,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide:
              const BorderSide(color: _accentBlue, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: _statusRed),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide:
              const BorderSide(color: _statusRed, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
            horizontal: 18, vertical: 16),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════════
// Issue Category Bottom Sheet (Two-Step Picker)
// ═══════════════════════════════════════════════════════════════════════════════

class _IssueCategorySheet extends StatefulWidget {
  final IssueCategory? selectedCategory;
  final String? selectedSubIssue;
  final AppColorScheme c;
  final void Function(IssueCategory category, String subIssue) onSelected;

  const _IssueCategorySheet({
    required this.selectedCategory,
    required this.selectedSubIssue,
    required this.c,
    required this.onSelected,
  });

  @override
  State<_IssueCategorySheet> createState() => _IssueCategorySheetState();
}

class _IssueCategorySheetState extends State<_IssueCategorySheet> {
  IssueCategory? _hoveredCategory;
  bool _showSubIssues = false;

  @override
  void initState() {
    super.initState();
    if (widget.selectedCategory != null) {
      _hoveredCategory = widget.selectedCategory;
      _showSubIssues   = true;
    }
  }

  void _selectCategory(IssueCategory cat) {
    setState(() {
      _hoveredCategory = cat;
      _showSubIssues   = true;
    });
  }

  void _selectSubIssue(String subIssue) {
    widget.onSelected(_hoveredCategory!, subIssue);
    Navigator.pop(context);
  }

  void _goBack() => setState(() => _showSubIssues = false);

  @override
  Widget build(BuildContext context) {
    final c = widget.c;

    return Container(
      constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.82),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius:
            const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [

          // ── Handle ──────────────────────────────────────────────────
          const SizedBox(height: 12),
          Container(
            width: 40, height: 4,
            decoration: BoxDecoration(
              color: c.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 16),

          // ── Header ──────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(children: [
              if (_showSubIssues)
                GestureDetector(
                  onTap: _goBack,
                  child: Container(
                    width: 36, height: 36,
                    decoration: BoxDecoration(
                      color: c.cardMid,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: c.border),
                    ),
                    child: Icon(Icons.arrow_back_ios_new_rounded,
                        color: c.textPrimary, size: 14),
                  ),
                )
              else
                Container(
                  width: 36, height: 36,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                        colors: [_accentBlue, _accentPurple]),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.category_rounded,
                      color: Colors.white, size: 18),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _showSubIssues
                          ? _hoveredCategory!.label
                          : 'Select Issue Category',
                      style: GoogleFonts.rajdhani(
                          color: c.textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w800),
                    ),
                    Text(
                      _showSubIssues
                          ? 'Choose your specific issue'
                          : 'What area needs help?',
                      style: GoogleFonts.rajdhani(
                          color: c.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              GestureDetector(
                onTap: () => Navigator.pop(context),
                child: Container(
                  width: 32, height: 32,
                  decoration: BoxDecoration(
                    color: c.cardMid,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.close_rounded,
                      color: c.textMuted, size: 16),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 4),

          // ── Step indicator ───────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: 20, vertical: 12),
            child: Row(children: [
              _stepDot(
                  label: '1',
                  active: !_showSubIssues,
                  done: _showSubIssues,
                  c: c),
              Expanded(
                child: Container(
                  height: 2,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: _showSubIssues
                        ? _accentBlue.withOpacity(0.6)
                        : c.border,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
              _stepDot(
                  label: '2',
                  active: _showSubIssues,
                  done: false,
                  c: c),
            ]),
          ),

          Divider(color: c.border, height: 1),

          // ── Content ──────────────────────────────────────────────────
          Flexible(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: _showSubIssues
                        ? const Offset(0.15, 0)
                        : const Offset(-0.15, 0),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              ),
              child: _showSubIssues
                  ? _buildSubIssueList(key: const ValueKey('sub'), c: c)
                  : _buildCategoryGrid(key: const ValueKey('cat'), c: c),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepDot({
    required String label,
    required bool active,
    required bool done,
    required AppColorScheme c,
  }) {
    return Container(
      width: 26, height: 26,
      decoration: BoxDecoration(
        color: done
            ? _statusGreen.withOpacity(0.2)
            : active
                ? _accentBlue.withOpacity(0.2)
                : c.cardMid,
        shape: BoxShape.circle,
        border: Border.all(
          color: done
              ? _statusGreen.withOpacity(0.6)
              : active
                  ? _accentBlue
                  : c.border,
        ),
      ),
      child: Center(
        child: done
            ? const Icon(Icons.check_rounded,
                color: _statusGreen, size: 13)
            : Text(label,
                style: TextStyle(
                    color: active ? _accentBlue : c.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w800)),
      ),
    );
  }

  Widget _buildCategoryGrid({Key? key, required AppColorScheme c}) {
    return ListView.builder(
      key: key,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: kIssueCategories.length,
      itemBuilder: (_, i) {
        final cat        = kIssueCategories[i];
        final isSelected = widget.selectedCategory?.id == cat.id;
        return GestureDetector(
          onTap: () => _selectCategory(cat),
          child: Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(
                horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: isSelected
                  ? cat.color.withOpacity(0.12)
                  : c.cardMid,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isSelected
                    ? cat.color.withOpacity(0.55)
                    : c.border,
              ),
            ),
            child: Row(children: [
              Container(
                width: 42, height: 42,
                decoration: BoxDecoration(
                  color: cat.color.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(cat.icon, color: cat.color, size: 20),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(cat.label,
                        style: GoogleFonts.rajdhani(
                            color: c.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700)),
                    Text('${cat.subIssues.length} issue types',
                        style: GoogleFonts.rajdhani(
                            color: c.textMuted, fontSize: 11)),
                  ],
                ),
              ),
              if (isSelected)
                Icon(Icons.check_circle_rounded,
                    color: cat.color, size: 20)
              else
                Icon(Icons.chevron_right_rounded,
                    color: c.textMuted, size: 22),
            ]),
          ),
        );
      },
    );
  }

  Widget _buildSubIssueList({Key? key, required AppColorScheme c}) {
    final cat = _hoveredCategory!;
    return ListView.builder(
      key: key,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: cat.subIssues.length,
      itemBuilder: (_, i) {
        final sub        = cat.subIssues[i];
        final isSelected = widget.selectedSubIssue == sub &&
            widget.selectedCategory?.id == cat.id;
        return GestureDetector(
          onTap: () => _selectSubIssue(sub),
          child: Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(
                horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: isSelected
                  ? cat.color.withOpacity(0.12)
                  : c.cardMid,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isSelected
                    ? cat.color.withOpacity(0.55)
                    : c.border,
              ),
            ),
            child: Row(children: [
              Container(
                width: 8, height: 8,
                decoration: BoxDecoration(
                  color: isSelected ? cat.color : c.textMuted,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(sub,
                    style: GoogleFonts.rajdhani(
                        color: isSelected
                            ? c.textPrimary
                            : c.textSub,
                        fontSize: 14,
                        fontWeight: isSelected
                            ? FontWeight.w700
                            : FontWeight.w500)),
              ),
              if (isSelected)
                Icon(Icons.check_rounded, color: cat.color, size: 18),
            ]),
          ),
        );
      },
    );
  }
}