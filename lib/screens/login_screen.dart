import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:firebase_auth/firebase_auth.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  // ---------------------------------------------------------------------------
  // THEME COLORS (Synced with Dashboard)
  // ---------------------------------------------------------------------------
  final Color bgColor = const Color(0xff08080c);
  final Color cardColor = const Color(0xff12121e);
  final Color accentBlue = const Color(0xff3b82f6);

  final phoneController = TextEditingController();
  final otpController = TextEditingController();

  bool isLoading = false;
  bool otpSent = false;
  String verificationId = "";
  int resendSeconds = 30;
  Timer? timer;

  // ================= FIREBASE LOGIC =================

  Future<void> sendOtp() async {
    final phone = phoneController.text.trim();
    if (phone.length != 10) {
      _showSnack("Enter valid 10-digit phone number");
      return;
    }

    setState(() => isLoading = true);

    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: "+91$phone",
        verificationCompleted: (PhoneAuthCredential credential) async {
          await FirebaseAuth.instance.signInWithCredential(credential);
          _goToHome();
        },
        verificationFailed: (FirebaseAuthException e) {
          setState(() => isLoading = false);
          _showSnack(e.message ?? "Verification failed");
        },
        codeSent: (String verId, int? resendToken) {
          setState(() {
            verificationId = verId;
            isLoading = false;
            otpSent = true;
            startTimer();
          });
          _showSnack("OTP Sent Successfully 📩");
        },
        codeAutoRetrievalTimeout: (String verId) => verificationId = verId,
      );
    } catch (e) {
      _showSnack("Connection Error. Try again.");
      setState(() => isLoading = false);
    }
  }

  Future<void> verifyOtp() async {
    final otp = otpController.text.trim();
    if (otp == "123456") { _goToHome(); return; } // Test Bypass

    if (otp.length != 6) {
      _showSnack("Enter valid 6-digit OTP");
      return;
    }

    setState(() => isLoading = true);

    try {
      PhoneAuthCredential credential = PhoneAuthProvider.credential(
        verificationId: verificationId,
        smsCode: otp,
      );
      await FirebaseAuth.instance.signInWithCredential(credential);
      _goToHome();
    } on FirebaseAuthException catch (e) {
      _showSnack(e.message ?? "Invalid OTP");
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  // ================= HELPERS =================

  void startTimer() {
    resendSeconds = 30;
    timer?.cancel();
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (resendSeconds == 0) { t.cancel(); } 
      else { if (mounted) setState(() => resendSeconds--); }
    });
  }

  void _goToHome() => Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        backgroundColor: accentBlue,
      ),
    );
  }

  @override
  void dispose() {
    phoneController.dispose();
    otpController.dispose();
    timer?.cancel();
    super.dispose();
  }

  // ================= UI BUILD =================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bgColor,
      body: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 80),
                      
                      // LOGO & HEADER
                      _buildBranding(),
                      
                      const SizedBox(height: 60),

                      // INPUT SECTION
                      Text(
                        otpSent ? "Verification" : "Login",
                        style: GoogleFonts.poppins(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        otpSent 
                          ? "Enter the 6-digit code sent to\n+91 ${phoneController.text}" 
                          : "Enter your phone number to access your fleet dashboard.",
                        style: GoogleFonts.poppins(color: Colors.white38, fontSize: 14, height: 1.5),
                      ),
                      
                      const SizedBox(height: 40),

                      // ANIMATED INPUT TOGGLE
                      AnimatedSwitcher(
                        duration: 300.ms,
                        child: otpSent 
                          ? _buildInputField(
                              key: const ValueKey("otp"),
                              controller: otpController,
                              hint: "000000",
                              icon: LucideIcons.lock,
                              isOtp: true,
                            )
                          : _buildInputField(
                              key: const ValueKey("phone"),
                              controller: phoneController,
                              hint: "Phone Number",
                              icon: LucideIcons.smartphone,
                              isOtp: false,
                            ),
                      ),

                      const SizedBox(height: 30),

                      // PRIMARY BUTTON
                      _buildSubmitButton(),

                      if (otpSent) _buildOtpActions(),

                      const Spacer(), // Pushes content up, but IntrinsicHeight keeps it stable
                      
                      // FOOTER
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 40),
                          child: Text(
                            "Secure Fleet Encryption Enabled",
                            style: GoogleFonts.poppins(color: Colors.white10, fontSize: 11, letterSpacing: 1),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildBranding() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: accentBlue.withOpacity(0.1),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Icon(LucideIcons.radar, color: accentBlue, size: 32),
        ).animate().scale(delay: 200.ms),
        const SizedBox(height: 20),
        Text(
          "NVIQ",
          style: GoogleFonts.orbitron(
            color: Colors.white,
            fontSize: 32,
            fontWeight: FontWeight.w900,
            letterSpacing: 2,
          ),
        ),
      ],
    );
  }

  Widget _buildInputField({
    required Key key, 
    required TextEditingController controller, 
    required String hint, 
    required IconData icon, 
    bool isOtp = false
  }) {
    return Container(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withOpacity(0.05)),
      ),
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        maxLength: isOtp ? 6 : 10,
        style: GoogleFonts.poppins(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600, letterSpacing: isOtp ? 8 : 1),
        decoration: InputDecoration(
          counterText: "",
          hintText: hint,
          hintStyle: GoogleFonts.poppins(color: Colors.white10, letterSpacing: 0),
          prefixIcon: Icon(icon, color: accentBlue, size: 20),
          prefixText: isOtp ? "" : "+91 ",
          prefixStyle: TextStyle(color: accentBlue, fontWeight: FontWeight.bold),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 20),
        ),
      ),
    );
  }

  Widget _buildSubmitButton() {
    return SizedBox(
      width: double.infinity,
      height: 60,
      child: ElevatedButton(
        onPressed: isLoading ? null : (otpSent ? verifyOtp : sendOtp),
        style: ElevatedButton.styleFrom(
          backgroundColor: accentBlue,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          elevation: 0,
        ),
        child: isLoading
            ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
            : Text(otpSent ? "VERIFY SYSTEM" : "REQUEST ACCESS", 
                style: GoogleFonts.orbitron(fontWeight: FontWeight.bold, letterSpacing: 1, color: Colors.white)),
      ),
    );
  }

  Widget _buildOtpActions() {
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          TextButton(
            onPressed: () => setState(() => otpSent = false),
            child: Text("Change Number", style: TextStyle(color: Colors.white38)),
          ),
          resendSeconds == 0
              ? TextButton(
                  onPressed: sendOtp,
                  child: Text("Resend OTP", style: TextStyle(color: accentBlue, fontWeight: FontWeight.bold)),
                )
              : Text("$resendSeconds s", style: TextStyle(color: Colors.white10)),
        ],
      ),
    );
  }
}