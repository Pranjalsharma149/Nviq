import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:math' as math;

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> with TickerProviderStateMixin {
  bool _isEditing = false;
  bool _isLoading = false;

  // ✅ DYNAMIC USER DATA (Pranjal Sharma from user-info)
  late Map<String, dynamic> _profile;
  late TextEditingController _nameController;
  late TextEditingController _emailController;
  late TextEditingController _phoneController;
  late TextEditingController _officeController;

  // Animation controllers
  late AnimationController _pulseController;
  late AnimationController _editController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    
    // ✅ YOUR REAL PROFILE DATA
    _profile = {
      "name": "Pranjal Sharma",
      "nviqId": "NV${math.Random().nextInt(999999).toString().padLeft(6, '0')}",
      "email": "pranjal.sharma@example.com",
      "phone": "+91 98765 43210",
      "homeOffice": "Agra, Uttar Pradesh",
      "role": "Junior Software Developer",
      "alertSetting": "All Alerts Enabled",
      "totalTrips": "1,847",
      "safetyScore": "98%",
      "joinDate": "Jan 2025",
      "vehiclesManaged": "24",
      "profilePhoto": null,
    };

    // Controllers for editing
    _nameController = TextEditingController(text: _profile["name"]);
    _emailController = TextEditingController(text: _profile["email"]);
    _phoneController = TextEditingController(text: _profile["phone"]);
    _officeController = TextEditingController(text: _profile["homeOffice"]);

    // Animations
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );
    _editController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _pulseAnimation = Tween<double>(begin: 0.98, end: 1.02).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    
    _pulseController.repeat(reverse: true);
    _loadProfile();
  }

  // ✅ PERSISTENT STORAGE
  Future<void> _loadProfile() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final profileJson = prefs.getString('user_profile');
      if (profileJson != null) {
        setState(() {
          _profile = Map<String, dynamic>.from({
            ..._profile,
            ...Map<String, dynamic>.from(profileJson as Map<dynamic, dynamic>)
          });
          _nameController.text = _profile["name"];
          _emailController.text = _profile["email"];
          _phoneController.text = _profile["phone"];
          _officeController.text = _profile["homeOffice"];
        });
      }
    } catch (e) {
      debugPrint("Profile load error: $e");
    }
  }

  Future<void> _saveProfile() async {
    setState(() => _isLoading = true);
    
    try {
      // Update profile data
      _profile["name"] = _nameController.text.trim();
      _profile["email"] = _emailController.text.trim();
      _profile["phone"] = _phoneController.text.trim();
      _profile["homeOffice"] = _officeController.text.trim();

      // Save to SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('user_profile', _profile.toString());

      // Show success
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.green,
            content: Row(
              children: [
                const SizedBox(width: 12),
                const Icon(Icons.check_circle, color: Colors.white),
                const SizedBox(width: 12),
                const Text("Profile updated successfully!", style: TextStyle(color: Colors.white)),
              ],
            ),
          ),
        );
      }

      setState(() {
        _isEditing = false;
        _isLoading = false;
      });

      _editController.reset();
      _editController.forward();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.red,
            content: Text("Failed to save profile"),
          ),
        );
      }
      setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _officeController.dispose();
    _pulseController.dispose();
    _editController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xff0F172A),
      appBar: AppBar(
        title: Text(
          "Profile",
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.bold,
            color: Colors.white,
            fontSize: 20,
          ),
        ),
        backgroundColor: const Color(0xff1E293B),
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white, size: 20),
          onPressed: () => Navigator.maybePop(context),
        ),
        actions: [
          if (!_isEditing)
            IconButton(
              onPressed: () => setState(() => _isEditing = true),
              icon: const Icon(Icons.edit, color: Colors.blueAccent),
              tooltip: "Edit Profile",
            ),
          if (_isEditing && !_isLoading)
            IconButton(
              onPressed: _saveProfile,
              icon: const Icon(Icons.save, color: Colors.green),
              tooltip: "Save Changes",
            ),
        ],
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            // 👤 MAIN PROFILE HEADER
            ScaleTransition(
              scale: _pulseAnimation,
              child: _buildProfileHeader(),
            ),

            const SizedBox(height: 32),

            // 📊 STATS ROW
            Row(
              children: [
                Expanded(child: _buildStatCard("Total Trips", _profile["totalTrips"], Icons.route, Colors.blueAccent)),
                const SizedBox(width: 16),
                Expanded(child: _buildStatCard("Safety Score", _profile["safetyScore"], Icons.security, Colors.greenAccent)),
                const SizedBox(width: 16),
                Expanded(child: _buildStatCard("Vehicles", _profile["vehiclesManaged"], Icons.directions_car, Colors.orangeAccent)),
              ],
            ),

            const SizedBox(height: 32),

            // 📋 CONTACT INFO SECTION
            _buildSectionHeader("Contact Information"),
            _buildEditableTile(Icons.email_outlined, "Email", _emailController, _isEditing),
            _buildEditableTile(Icons.phone_android_outlined, "Phone", _phoneController, _isEditing),
            _buildEditableTile(Icons.location_on_outlined, "Office Location", _officeController, _isEditing),

            const SizedBox(height: 24),

            // ⚙️ ACCOUNT INFO SECTION
            _buildSectionHeader("Account Details"),
            _buildInfoTile(Icons.badge_outlined, "NVIQ ID", _profile["nviqId"]),
            _buildInfoTile(Icons.work_outline, "Role", _profile["role"]),
            _buildInfoTile(Icons.notifications_outlined, "Alerts", _profile["alertSetting"]),
            _buildInfoTile(Icons.calendar_today, "Member Since", _profile["joinDate"]),

            const SizedBox(height: 32),

            // 🎛️ ACTIONS
            if (_isEditing) ...[
              SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton.icon(
                  onPressed: _isLoading ? null : _saveProfile,
                  icon: _isLoading 
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.save, size: 20),
                  label: Text(_isLoading ? "Saving..." : "SAVE CHANGES", style: GoogleFonts.poppins(fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],

            // 🚪 LOGOUT BUTTON
            SizedBox(
              width: double.infinity,
              height: 56,
              child: OutlinedButton.icon(
                onPressed: _showLogoutDialog,
                icon: const Icon(Icons.logout, color: Colors.redAccent),
                label: const Text("LOGOUT", style: TextStyle(fontWeight: FontWeight.bold, color: Colors.redAccent)),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Colors.redAccent),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
              ),
            ),

            const SizedBox(height: 40),
            Text(
              "NVIQ Fleet Manager v2.1.7",
              style: TextStyle(color: Colors.white24, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProfileHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withOpacity(0.08),
            Colors.transparent,
          ],
        ),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Colors.white.withOpacity(0.12)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.2),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        children: [
          GestureDetector(
            onTap: _pickProfilePhoto,
            child: Stack(
              children: [
                Container(
                  width: 100,
                  height: 100,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [Color(0xff3B82F6), Color(0xff1D4ED8)],
                    ),
                  ),
                  child: _isEditing
                    ? const Icon(Icons.camera_alt, size: 50, color: Colors.white)
                    : const Icon(Icons.person, size: 50, color: Colors.white),
                ),
                if (_isEditing)
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(
                        color: Colors.green,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.add, size: 16, color: Colors.white),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          if (_isEditing)
            TextField(
              controller: _nameController,
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
              decoration: const InputDecoration(
                border: InputBorder.none,
                hintText: "Enter your name",
                hintStyle: TextStyle(color: Colors.white54, fontSize: 24),
              ),
            )
          else
            Text(
              _profile["name"],
              style: GoogleFonts.poppins(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
          const SizedBox(height: 8),
          Text(
            "NVIQ ID: ${_profile["nviqId"]}",
            style: TextStyle(
              color: Colors.blueAccent,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.white.withOpacity(0.05), Colors.transparent],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withOpacity(0.2),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(height: 12),
          Text(
            value,
            style: GoogleFonts.poppins(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              color: Colors.white60,
              fontSize: 12,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 8, bottom: 20, top: 8),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 24,
            decoration: BoxDecoration(
              color: Colors.blueAccent,
              borderRadius: BorderRadius.horizontal(right: Radius.circular(2)),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            title.toUpperCase(),
            style: GoogleFonts.poppins(
              color: Colors.blueAccent,
              fontSize: 14,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditableTile(IconData icon, String title, TextEditingController controller, bool isEditing) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.04),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.blueAccent.withOpacity(0.1),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: Colors.blueAccent, size: 22),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: Colors.white60,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 8),
                if (isEditing)
                  TextField(
                    controller: controller,
                    style: const TextStyle(color: Colors.white, fontSize: 16),
                    decoration: InputDecoration(
                      hintText: "Enter $title",
                      hintStyle: TextStyle(color: Colors.white38),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  )
                else
                  Text(
                    controller.text,
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w500),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoTile(IconData icon, String title, String value) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.03),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.greenAccent.withOpacity(0.1),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: Colors.greenAccent, size: 22),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: Colors.white60,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ACTION METHODS
  void _pickProfilePhoto() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text("📸 Profile photo picker coming soon!"),
        backgroundColor: Colors.blueAccent,
      ),
    );
  }

  void _showLogoutDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xff1E293B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.logout, color: Colors.redAccent),
            SizedBox(width: 12),
            Text("Logout?", style: TextStyle(color: Colors.white)),
          ],
        ),
        content: const Text(
          "You will need to login again to access your fleet data.",
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Stay", style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () {
              Navigator.pop(context);
              Navigator.pop(context); // Back to login
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text("👋 Logged out successfully")),
              );
            },
            child: const Text("LOGOUT", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }
}