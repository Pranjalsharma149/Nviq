import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'support_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// SIMPLE IN-APP LOCALE NOTIFIER
// Put this in a shared file (e.g. lib/providers/locale_provider.dart) and
// wrap your MaterialApp with it. For now it lives here for self-containment.
// ─────────────────────────────────────────────────────────────────────────────
class LocaleProvider extends ChangeNotifier {
  static final LocaleProvider _instance = LocaleProvider._();
  factory LocaleProvider() => _instance;
  LocaleProvider._();

  String _langCode = 'en';
  String get langCode => _langCode;

  void setLanguage(String code) {
    _langCode = code;
    notifyListeners();
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// STRINGS — English & Hindi
// ─────────────────────────────────────────────────────────────────────────────
class _S {
  static const _en = {
    'settings':               'Settings',
    'notifications':          'Notifications',
    'push_notif':             'Push Notifications',
    'push_notif_sub':         'Receive alerts for critical fleet events',
    'sound_alerts':           'Sound Alerts',
    'sound_alerts_sub':       'Audio alerts for overspeed, geofence & ignition',
    'vibration':              'Vibration',
    'vibration_sub':          'Vibrate on incoming alerts',
    'tracking':               'Tracking',
    'live_location':          'Live Location Tracking',
    'live_location_sub':      'Enable real-time GPS tracking for all vehicles',
    'background_tracking':    'Background Tracking',
    'background_tracking_sub':'Keep tracking even when app is minimised',
    'high_accuracy':          'High Accuracy Mode',
    'high_accuracy_sub':      'Use GPS + Network for better precision (higher battery)',
    'alerts_config':          'Alert Configuration',
    'overspeed_alert':        'Overspeed Alert',
    'overspeed_alert_sub':    'Alert when vehicle exceeds speed limit',
    'idle_alert':             'Idle Alert',
    'idle_alert_sub':         'Alert when vehicle is idle for too long',
    'geofence_alert':         'Geofence Alerts',
    'geofence_alert_sub':     'Alert on geofence entry & exit events',
    'reports':                'Reports & Export',
    'auto_report':            'Auto Daily Report',
    'auto_report_sub':        'Generate & send daily fleet summary automatically',
    'language':               'Language',
    'select_language':        'Select Language',
    'gps_info':               'GPS Information',
    'gps_protocol':           'GPS Protocol',
    'gps_type':               'Tracker Type',
    'gps_update_rate':        'Update Rate',
    'fleet_info':             'Fleet Info',
    'app_version':            'App Version',
    'contact_support':        'Contact Support',
    'contact_support_sub':    'Reach our team for help',
    'copyright':              '© 2025 NVIQ Fleet Systems',
  };

  static const _hi = {
    'settings':               'सेटिंग्स',
    'notifications':          'सूचनाएं',
    'push_notif':             'पुश नोटिफिकेशन',
    'push_notif_sub':         'महत्वपूर्ण फ्लीट घटनाओं के लिए अलर्ट प्राप्त करें',
    'sound_alerts':           'ध्वनि अलर्ट',
    'sound_alerts_sub':       'ओवरस्पीड, जियोफेंस और इग्निशन के लिए ऑडियो अलर्ट',
    'vibration':              'वाइब्रेशन',
    'vibration_sub':          'अलर्ट आने पर फ़ोन वाइब्रेट करें',
    'tracking':               'ट्रैकिंग',
    'live_location':          'लाइव लोकेशन ट्रैकिंग',
    'live_location_sub':      'सभी वाहनों के लिए रियल-टाइम GPS ट्रैकिंग सक्षम करें',
    'background_tracking':    'बैकग्राउंड ट्रैकिंग',
    'background_tracking_sub':'ऐप मिनिमाइज़ होने पर भी ट्रैकिंग जारी रखें',
    'high_accuracy':          'हाई एक्यूरेसी मोड',
    'high_accuracy_sub':      'बेहतर सटीकता के लिए GPS + नेटवर्क उपयोग करें',
    'alerts_config':          'अलर्ट कॉन्फ़िगरेशन',
    'overspeed_alert':        'ओवरस्पीड अलर्ट',
    'overspeed_alert_sub':    'वाहन की गति सीमा पार करने पर अलर्ट',
    'idle_alert':             'आइडल अलर्ट',
    'idle_alert_sub':         'वाहन बहुत देर तक रुका रहने पर अलर्ट',
    'geofence_alert':         'जियोफेंस अलर्ट',
    'geofence_alert_sub':     'जियोफेंस में प्रवेश और निकास पर अलर्ट',
    'reports':                'रिपोर्ट और निर्यात',
    'auto_report':            'स्वचालित दैनिक रिपोर्ट',
    'auto_report_sub':        'प्रतिदिन फ्लीट सारांश स्वचालित रूप से भेजें',
    'language':               'भाषा',
    'select_language':        'भाषा चुनें',
    'gps_info':               'GPS जानकारी',
    'gps_protocol':           'GPS प्रोटोकॉल',
    'gps_type':               'ट्रैकर प्रकार',
    'gps_update_rate':        'अपडेट दर',
    'fleet_info':             'फ्लीट जानकारी',
    'app_version':            'ऐप संस्करण',
    'contact_support':        'सहायता से संपर्क करें',
    'contact_support_sub':    'मदद के लिए हमारी टीम से संपर्क करें',
    'copyright':              '© 2025 NVIQ फ्लीट सिस्टम्स',
  };

  static String t(String key, String langCode) {
    final map = langCode == 'hi' ? _hi : _en;
    return map[key] ?? key;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// SETTINGS SCREEN
// ─────────────────────────────────────────────────────────────────────────────
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  // ── Theme ──────────────────────────────────────────────────────────────────
  static const _bg      = Color(0xff08080c);
  static const _card    = Color(0xff12121e);
  static const _blue    = Color(0xff3b82f6);
  static const _green   = Color(0xff10b981);

  // ── Language ───────────────────────────────────────────────────────────────
  final _locale = LocaleProvider();
  String get _lang => _locale.langCode;
  String _t(String key) => _S.t(key, _lang);

  static const _languages = [
    {'code': 'en', 'label': 'English',  'flag': '🇬🇧'},
    {'code': 'hi', 'label': 'हिन्दी',   'flag': '🇮🇳'},
    // Add more languages here later ↓
    // {'code': 'ta', 'label': 'தமிழ்',   'flag': '🇮🇳'},
    // {'code': 'te', 'label': 'తెలుగు',  'flag': '🇮🇳'},
    // {'code': 'mr', 'label': 'मराठी',   'flag': '🇮🇳'},
  ];

  // ── Toggle states — all default to enabled ─────────────────────────────────
  bool _pushNotif          = true;
  bool _soundAlerts        = true;
  bool _vibration          = true;
  bool _liveLocation       = true;
  bool _backgroundTracking = true;
  bool _highAccuracy       = false;  // off by default (battery intensive)
  bool _overspeedAlert     = true;
  bool _idleAlert          = true;
  bool _geofenceAlert      = true;
  bool _autoReport         = false;

  // ── GPS info — replace with real values from your provider ────────────────
  static const _gpsProtocol  = 'GT06 / GPRS';
  static const _trackerType  = '2G GPS Tracker';
  static const _updateRate   = 'Every 10 seconds';
  static const _appVersion   = '2.1.7';

  @override
  void initState() {
    super.initState();
    _locale.addListener(_onLocaleChange);
  }

  void _onLocaleChange() => setState(() {});

  @override
  void dispose() {
    _locale.removeListener(_onLocaleChange);
    super.dispose();
  }

  // ── Build ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _card,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              color: Colors.white, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          _t('settings'),
          style: GoogleFonts.poppins(
              color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── 1. Notifications ────────────────────────────────────────────
            _sectionHeader(_t('notifications'), Icons.notifications_rounded),
            _toggle(
              title:    _t('push_notif'),
              subtitle: _t('push_notif_sub'),
              icon:     Icons.notifications_active_rounded,
              color:    _blue,
              value:    _pushNotif,
              onChanged:(v) => setState(() => _pushNotif = v),
            ),
            _toggle(
              title:    _t('sound_alerts'),
              subtitle: _t('sound_alerts_sub'),
              icon:     Icons.volume_up_rounded,
              color:    const Color(0xff06b6d4),
              value:    _soundAlerts,
              onChanged:(v) => setState(() => _soundAlerts = v),
            ),
            _toggle(
              title:    _t('vibration'),
              subtitle: _t('vibration_sub'),
              icon:     Icons.vibration_rounded,
              color:    const Color(0xffa855f7),
              value:    _vibration,
              onChanged:(v) => setState(() => _vibration = v),
            ),

            const SizedBox(height: 24),

            // ── 2. Tracking ─────────────────────────────────────────────────
            _sectionHeader(_t('tracking'), Icons.gps_fixed_rounded),
            _toggle(
              title:    _t('live_location'),
              subtitle: _t('live_location_sub'),
              icon:     Icons.location_on_rounded,
              color:    _green,
              value:    _liveLocation,
              onChanged:(v) => setState(() => _liveLocation = v),
            ),
            _toggle(
              title:    _t('background_tracking'),
              subtitle: _t('background_tracking_sub'),
              icon:     Icons.layers_rounded,
              color:    const Color(0xff10b981),
              value:    _backgroundTracking,
              onChanged:(v) => setState(() => _backgroundTracking = v),
            ),
            _toggle(
              title:    _t('high_accuracy'),
              subtitle: _t('high_accuracy_sub'),
              icon:     Icons.my_location_rounded,
              color:    const Color(0xfff59e0b),
              value:    _highAccuracy,
              onChanged:(v) => setState(() => _highAccuracy = v),
              warn:     true,
            ),

            const SizedBox(height: 24),

            // ── 3. Alert Configuration ──────────────────────────────────────
            _sectionHeader(_t('alerts_config'), Icons.tune_rounded),
            _toggle(
              title:    _t('overspeed_alert'),
              subtitle: _t('overspeed_alert_sub'),
              icon:     Icons.speed_rounded,
              color:    const Color(0xffef4444),
              value:    _overspeedAlert,
              onChanged:(v) => setState(() => _overspeedAlert = v),
            ),
            _toggle(
              title:    _t('idle_alert'),
              subtitle: _t('idle_alert_sub'),
              icon:     Icons.hourglass_bottom_rounded,
              color:    const Color(0xfff97316),
              value:    _idleAlert,
              onChanged:(v) => setState(() => _idleAlert = v),
            ),
            _toggle(
              title:    _t('geofence_alert'),
              subtitle: _t('geofence_alert_sub'),
              icon:     Icons.fence_rounded,
              color:    const Color(0xfff59e0b),
              value:    _geofenceAlert,
              onChanged:(v) => setState(() => _geofenceAlert = v),
            ),

            const SizedBox(height: 24),

            // ── 4. Reports ──────────────────────────────────────────────────
            _sectionHeader(_t('reports'), Icons.analytics_rounded),
            _toggle(
              title:    _t('auto_report'),
              subtitle: _t('auto_report_sub'),
              icon:     Icons.summarize_rounded,
              color:    _blue,
              value:    _autoReport,
              onChanged:(v) => setState(() => _autoReport = v),
            ),

            const SizedBox(height: 24),

            // ── 5. Language ─────────────────────────────────────────────────
            _sectionHeader(_t('language'), Icons.language_rounded),
            _languageTile(),

            const SizedBox(height: 24),

            // ── 6. GPS Information ──────────────────────────────────────────
            _sectionHeader(_t('gps_info'), Icons.satellite_alt_rounded),
            _infoTile(_t('gps_protocol'), _gpsProtocol,
                Icons.settings_input_antenna_rounded,
                const Color(0xff10b981)),
            _infoTile(_t('gps_type'), _trackerType,
                Icons.gps_fixed_rounded, _blue),
            _infoTile(_t('gps_update_rate'), _updateRate,
                Icons.update_rounded, const Color(0xffa855f7)),
            _infoTile(_t('app_version'), _appVersion,
                Icons.info_outline_rounded, Colors.white38),

            const SizedBox(height: 24),

            // ── 7. Support ──────────────────────────────────────────────────
            _sectionHeader(_t('fleet_info'), Icons.support_agent_rounded),
            _actionTile(
              title:    _t('contact_support'),
              subtitle: _t('contact_support_sub'),
              icon:     Icons.headset_mic_rounded,
              color:    _blue,
              onTap:    () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const SupportScreen()),
              ),
            ),

            const SizedBox(height: 40),
            Center(
              child: Text(
                _t('copyright'),
                style: GoogleFonts.poppins(
                    color: Colors.white24, fontSize: 11),
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  // ── SECTION HEADER ─────────────────────────────────────────────────────────
  Widget _sectionHeader(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 18,
            decoration: BoxDecoration(
              color: _blue,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 10),
          Icon(icon, color: _blue, size: 16),
          const SizedBox(width: 8),
          Text(
            title.toUpperCase(),
            style: GoogleFonts.poppins(
              color: _blue,
              fontSize: 12,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.2,
            ),
          ),
        ],
      ),
    );
  }

  // ── TOGGLE TILE ────────────────────────────────────────────────────────────
  Widget _toggle({
    required String    title,
    required String    subtitle,
    required IconData  icon,
    required Color     color,
    required bool      value,
    required Function(bool) onChanged,
    bool warn = false,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: value
              ? color.withOpacity(0.3)
              : Colors.white.withOpacity(0.05),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 14)),
                Text(subtitle,
                    style: GoogleFonts.poppins(
                        color: Colors.white38, fontSize: 11)),
                if (warn && value)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        const Icon(Icons.battery_alert_rounded,
                            color: Color(0xfff59e0b), size: 11),
                        const SizedBox(width: 4),
                        Text('Uses more battery',
                            style: GoogleFonts.poppins(
                                color: const Color(0xfff59e0b),
                                fontSize: 10)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeColor: color,
            activeTrackColor: color.withOpacity(0.25),
            inactiveTrackColor: Colors.white10,
            inactiveThumbColor: Colors.white30,
          ),
        ],
      ),
    );
  }

  // ── INFO TILE ──────────────────────────────────────────────────────────────
  Widget _infoTile(String title, String value, IconData icon, Color color) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withOpacity(0.05)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withOpacity(0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(title,
                style: GoogleFonts.poppins(
                    color: Colors.white60, fontSize: 14)),
          ),
          Text(value,
              style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 13)),
        ],
      ),
    );
  }

  // ── ACTION TILE ────────────────────────────────────────────────────────────
  Widget _actionTile({
    required String    title,
    required String    subtitle,
    required IconData  icon,
    required Color     color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withOpacity(0.05)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: GoogleFonts.poppins(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 14)),
                  Text(subtitle,
                      style: GoogleFonts.poppins(
                          color: Colors.white38, fontSize: 11)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded,
                color: Colors.white24, size: 22),
          ],
        ),
      ),
    );
  }

  // ── LANGUAGE TILE ──────────────────────────────────────────────────────────
  Widget _languageTile() {
    final current = _languages.firstWhere(
      (l) => l['code'] == _lang,
      orElse: () => _languages.first,
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _blue.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _blue.withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.translate_rounded,
                color: _blue, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_t('select_language'),
                    style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 14)),
                Text(
                  '${current['flag']} ${current['label']}',
                  style: GoogleFonts.poppins(
                      color: _blue, fontSize: 12),
                ),
              ],
            ),
          ),
          // Dropdown
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _lang,
              dropdownColor: const Color(0xff1a1a2e),
              borderRadius: BorderRadius.circular(16),
              icon: const Icon(Icons.expand_more_rounded,
                  color: Colors.white54, size: 20),
              items: _languages.map((l) {
                return DropdownMenuItem<String>(
                  value: l['code'],
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(l['flag']!,
                          style: const TextStyle(fontSize: 18)),
                      const SizedBox(width: 8),
                      Text(l['label']!,
                          style: GoogleFonts.poppins(
                              color: Colors.white, fontSize: 13)),
                    ],
                  ),
                );
              }).toList(),
              onChanged: (code) {
                if (code != null) {
                  _locale.setLanguage(code);
                  // Force full rebuild via setState too
                  setState(() {});
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        code == 'hi'
                            ? 'भाषा हिन्दी में बदली गई'
                            : 'Language changed to English',
                        style: GoogleFonts.poppins(),
                      ),
                      backgroundColor: _blue,
                      behavior: SnackBarBehavior.floating,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  // ── SUPPORT BOTTOM SHEET ───────────────────────────────────────────────────
  void _showSupportSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border.all(color: Colors.white10),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40, height: 4,
              decoration: BoxDecoration(
                  color: Colors.white10,
                  borderRadius: BorderRadius.circular(10)),
            ),
            const SizedBox(height: 20),
            const Icon(Icons.support_agent_rounded,
                color: _blue, size: 40),
            const SizedBox(height: 12),
            Text('NVIQ Support',
                style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text('We\'re here to help you 24/7',
                style:
                    GoogleFonts.poppins(color: Colors.white38, fontSize: 13)),
            const SizedBox(height: 24),
            _supportOption(Icons.email_rounded, 'Email Support',
                'support@nviq.in', const Color(0xfff59e0b)),
            const SizedBox(height: 10),
            _supportOption(Icons.phone_rounded, 'Call Support',
                '+91 1800-XXX-XXXX', _green),
            const SizedBox(height: 10),
            _supportOption(Icons.chat_rounded, 'WhatsApp',
                'Chat with us on WhatsApp', const Color(0xff25d366)),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _supportOption(IconData icon, String label, String sub, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withOpacity(0.2)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: GoogleFonts.poppins(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 13)),
              Text(sub,
                  style: GoogleFonts.poppins(
                      color: Colors.white38, fontSize: 11)),
            ],
          ),
        ],
      ),
    );
  }
}