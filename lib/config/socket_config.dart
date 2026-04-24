/// ─────────────────────────────────────────────
/// SOCKET CONFIGURATION (FLEET REAL-TIME SYSTEM)
/// ─────────────────────────────────────────────

class SocketConfig {
  // ───────────────── CONNECTION ─────────────────
  static const int maxReconnectAttempts = 5;

  static const Duration reconnectDelay = Duration(seconds: 2);

  static const Duration heartbeatInterval = Duration(seconds: 15);

  static const Duration connectionTimeout = Duration(seconds: 10);

  // ───────────────── EVENTS ─────────────────
  static const String eventVehicleMovement = "vehicle_movement";
  static const String eventVehicleUpdate   = "vehicle_update";
  static const String eventNewAlert        = "new_alert";

  static const String eventSubscribeFleet   = "subscribe_fleet";
  static const String eventUnsubscribeFleet = "unsubscribe_fleet";
  static const String eventVehiclePing      = "vehicle_ping";

  static const String eventConnect         = "connect";
  static const String eventDisconnect      = "disconnect";

  // ───────────────── PAYLOAD KEYS ─────────────────
  static const String keyType = "type";
  static const String keyData = "data";

  static const String keyVehicleId = "vehicleId";
  static const String keyLat = "lat";
  static const String keyLng = "lng";
  static const String keySpeed = "speed";
  static const String keyHeading = "heading";
  static const String keyStatus = "status";

  // ───────────────── STATUS FLAGS ─────────────────
  static const String statusConnected = "connected";
  static const String statusDisconnected = "disconnected";
  static const String statusError = "error";
  static const String statusManualDisconnect = "manual_disconnect";

  // ───────────────── FLEET SETTINGS ─────────────────
  static const int maxVehiclesPerSocket = 500;
  static const int updateThrottleMs = 800;

  // ───────────────── DEBUG ─────────────────
  static const bool enableLogs = true;

  static void log(String message) {
    if (enableLogs) {
      // ignore: avoid_print
      print("[SOCKET] $message");
    }
  }
}