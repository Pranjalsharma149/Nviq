// lib/config/server_config.dart

class ServerConfig {
  // ───────────────── CONNECTION SETTINGS ─────────────────
  static const String _localUrl = 'http://192.168.1.5:5000'; // ✅ your PC IP
  static const String _ngrokUrl = 'https://nviqbackend-1.onrender.com';
  
  // ✅ false = use local IP (faster, stable)
  // ✅ true  = use ngrok (when phone is on mobile data)
  static const bool _useNgrok = true;
  
  static const String serverUrl = _useNgrok ? _ngrokUrl : _localUrl;
  static const int timeoutSeconds = 60;

  // ───────────────── AUTH / TEST MODE ─────────────────
  static const bool   testMode  = true;
  static const String testOtp   = '123456';
  static const String testPhone = '9999999999';

  // ───────────────── NGROK SPECIAL HEADER ─────────────────
  static const Map<String, String> ngrokHeaders = {
    'ngrok-skip-browser-warning': 'true',
  };
}