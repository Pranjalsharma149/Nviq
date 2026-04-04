import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:flutter_animate/flutter_animate.dart';

class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key});

  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  String selectedIssue = "Device Issue";
  String priority = "Medium";
  final TextEditingController _vehicleCtrl = TextEditingController();
  final TextEditingController _descriptionCtrl = TextEditingController();

  final List<String> issues = [
    "Device Issue", "Tracking Problem", "Fuel Sensor Issue",
    "Account Problem", "Geofence Setup", "Alert Configuration",
  ];

  final List<String> priorities = ["Low", "Medium", "High", "Critical"];

  @override
  void dispose() {
    _vehicleCtrl.dispose();
    _descriptionCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xff0F172A),
      appBar: AppBar(
        title: Text("Support Center", style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: Colors.white, fontSize: 18)),
        backgroundColor: const Color(0xff1E293B),
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(icon: const Icon(Icons.phone, color: Colors.green), onPressed: _launchCall),
        ],
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 🟢 LIVE STATUS INDICATOR
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [Colors.green.withOpacity(0.15), Colors.green.withOpacity(0.05)]),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.green.withOpacity(0.3)),
              ),
              child: Row(
                children: [
                  Stack(
                    children: [
                      const Icon(LucideIcons.headphones, color: Colors.green, size: 24),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          width: 12,
                          height: 12,
                          decoration: const BoxDecoration(color: Colors.green, shape: BoxShape.circle),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text("Support Agents Online", style: GoogleFonts.poppins(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 15)),
                        Text("24/7 • Response <5min", style: GoogleFonts.poppins(color: Colors.green, fontSize: 13)),
                      ],
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _launchChat,
                    icon: const Icon(Icons.chat, size: 16),
                    label: const Text("CHAT", style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ).animate().fadeIn(duration: 400.ms).slideY(begin: 0.1),

            const SizedBox(height: 28),

            // 📞 QUICK ACTIONS GRID
            Text("Quick Actions", style: GoogleFonts.poppins(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              childAspectRatio: 1.2,
              children: [
                _quickActionCard(Icons.phone, "Call Support", "1800-123-4567", Colors.green, _launchCall),
                _quickActionCard(Icons.message, "Live Chat", "Instant Reply", Colors.blueAccent, _launchChat),
                _quickActionCard(Icons.video_call, "Video Call", "Screen Share", Colors.purpleAccent, _launchVideoCall),
                _quickActionCard(Icons.file_present, "Submit Ticket", "Detailed Issue", Colors.orangeAccent, () {}),
              ],
            ).animate().fadeIn(delay: 200.ms),

            const SizedBox(height: 32),

            // 📝 FULL TICKET SYSTEM
            Text("Raise Support Ticket", style: GoogleFonts.poppins(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Colors.white.withOpacity(0.03), Colors.transparent]),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.white.withOpacity(0.1)),
              ),
              child: Column(
                children: [
                  DropdownButtonFormField<String>(
                    value: selectedIssue,
                    dropdownColor: const Color(0xff1E293B),
                    style: const TextStyle(color: Colors.white, fontSize: 15),
                    decoration: _inputDecoration("Issue Category", LucideIcons.alertCircle),
                    items: issues.map((e) => DropdownMenuItem(value: e, child: Text(e, style: const TextStyle(fontSize: 15)))).toList(),
                    onChanged: (val) => setState(() => selectedIssue = val!),
                  ),
                  const SizedBox(height: 20),
                  DropdownButtonFormField<String>(
                    value: priority,
                    dropdownColor: const Color(0xff1E293B),
                    style: const TextStyle(color: Colors.white, fontSize: 15),
                    decoration: _inputDecoration("Priority", LucideIcons.gauge),
                    items: priorities.map((e) => DropdownMenuItem(value: e, child: Text(e, style: const TextStyle(fontSize: 15)))).toList(),
                    onChanged: (val) => setState(() => priority = val!),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _vehicleCtrl,
                    style: const TextStyle(color: Colors.white, fontSize: 15),
                    decoration: _inputDecoration("Vehicle ID / Registration", LucideIcons.truck),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _descriptionCtrl,
                    maxLines: 4,
                    style: const TextStyle(color: Colors.white, fontSize: 15),
                    decoration: _inputDecoration("Describe your issue...", LucideIcons.messageSquare),
                  ),
                  const SizedBox(height: 28),
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: ElevatedButton(
                      onPressed: _submitTicket,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xff3B82F6),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        elevation: 0,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.send, size: 20),
                          const SizedBox(width: 8),
                          Text("SUBMIT TICKET", style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ).animate().fadeIn(delay: 400.ms).slideY(begin: 0.2),

            const SizedBox(height: 60),
          ],
        ),
      ),
    );
  }

  void _launchCall() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(behavior: SnackBarBehavior.floating, backgroundColor: Colors.green, content: Text("Calling 1800-123-4567...")),
    );
  }

  void _launchChat() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(behavior: SnackBarBehavior.floating, backgroundColor: Colors.blueAccent, content: Text("Opening live chat...")),
    );
  }

  void _launchVideoCall() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(behavior: SnackBarBehavior.floating, backgroundColor: Colors.purpleAccent, content: Text("Starting video support...")),
    );
  }

  void _submitTicket() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
        backgroundColor: Colors.green,
        content: Text(
          "Ticket #NV${DateTime.now().millisecond} submitted successfully!\nResponse within ${_getResponseTime()}",
        ),
      ),
    );

    _vehicleCtrl.clear();
    _descriptionCtrl.clear();
    setState(() {
      selectedIssue = "Device Issue";
      priority = "Medium";
    });
  }

  String _getResponseTime() {
    switch (priority) {
      case "Critical": return "15 mins";
      case "High": return "1 hour";
      case "Medium": return "4 hours";
      default: return "24 hours";
    }
  }

  Widget _quickActionCard(IconData icon, String title, String subtitle, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [color.withOpacity(0.15), color.withOpacity(0.05)]),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withOpacity(0.3)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 32),
            const SizedBox(height: 12),
            Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14), textAlign: TextAlign.center),
            Text(subtitle, style: const TextStyle(color: Colors.white70, fontSize: 12), textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: Colors.white38, fontSize: 14),
      prefixIcon: Icon(icon, color: Colors.blueAccent.withOpacity(0.8), size: 22),
      filled: true,
      fillColor: Colors.white.withOpacity(0.06),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: Colors.white.withOpacity(0.15)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Colors.blueAccent, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
    );
  }
}