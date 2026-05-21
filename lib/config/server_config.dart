// lib/config/server_config.dart

class ServerConfig {
  // ───────────────── CONNECTION SETTINGS ─────────────────
  static const String _localUrl  = 'http://192.168.29.204:5001';
  static const String _renderUrl = 'https://nviqbackend-1.onrender.com';


  static const bool _useRender = true;

  static const String serverUrl     = _useRender ? _renderUrl : _localUrl;
  static const int    timeoutSeconds = 60;

  // ───────────────── AUTH / TEST MODE ─────────────────
  static const bool   testMode  = false;   // ← TURN OFF for real OTP
  static const String testOtp   = '123456';
  static const String testPhone = '9999999999';

  // ───────────────── EXTRA HEADERS ─────────────────
  static const Map<String, String> ngrokHeaders = {
    'ngrok-skip-browser-warning': 'true',
  };
}