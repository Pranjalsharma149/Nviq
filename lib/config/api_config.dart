// lib/config/api_config.dart

class ApiConfig {
  // ───────────────── CONNECTION ─────────────────
  
  // Your active ngrok URL from your terminal. 
  // Make sure it starts with 'https://' and has NO trailing slash at the end.
  static const String baseUrl  = "https://nviqbackend-1.onrender.com";
  // static const String baseUrl  = "http://192.168.29.204:5001";

  // Increased to 30000ms (30 seconds) to account for tunnel overhead.
  static const int timeout = 30000;

  // ───────────────── NGROK HEADERS ─────────────────
  
  /// These headers are MANDATORY for ngrok free tier. 
  /// Without 'ngrok-skip-browser-warning', your login will FAIL 
  /// because ngrok will send a HTML warning page instead of your API data.
  static Map<String, String> get headers => {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
    'ngrok-skip-browser-warning': 'true',
  };
}