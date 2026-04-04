import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';

class ApiService {
  // ================= CONFIGURATION =================
  static const String baseUrl = "http://10.0.2.2:5000/api";
  
  // Timeout durations
  static const Duration defaultTimeout = Duration(seconds: 10);
  static const Duration timeout2G = Duration(seconds: 30);
  static const Duration timeout3G = Duration(seconds: 20);
  
  // Current network type (can be updated dynamically)
  static String _currentNetworkType = '4g';
  
  // ================= VEHICLES =================
  
  /// Register a new vehicle
  static Future<bool> registerVehicle(Map<String, dynamic> data) async {
    try {
      final timeout = _getTimeoutForNetwork();
      
      final res = await http.post(
        Uri.parse("$baseUrl/vehicles"),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode(data),
      ).timeout(timeout);
      
      return res.statusCode == 200 || res.statusCode == 201;
    } on TimeoutException {
      debugPrint("⏱️ Vehicle registration timeout");
      return false;
    } catch (e) {
      debugPrint("❌ Register vehicle error: $e");
      return false;
    }
  }

  /// Fetch all live vehicles
  static Future<List<dynamic>> fetchLiveVehicles({bool minimal = false}) async {
    try {
      final timeout = _getTimeoutForNetwork();
      
      // Add query parameter for minimal data (2G optimization)
      final url = minimal 
          ? "$baseUrl/vehicles?minimal=true"
          : "$baseUrl/vehicles";
      
      final res = await http.get(
        Uri.parse(url),
        headers: {"Content-Type": "application/json"},
      ).timeout(timeout);
      
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        
        // If minimal mode, filter only essential fields
        if (minimal && data is List) {
          return data.map((vehicle) => {
            'id': vehicle['id'],
            'name': vehicle['name'],
            'lat': vehicle['lat'],
            'lng': vehicle['lng'],
            'status': vehicle['status'],
            'speed': vehicle['speed'],
          }).toList();
        }
        
        return data;
      }
      return [];
    } on TimeoutException {
      debugPrint("⏱️ Fetch vehicles timeout");
      return [];
    } catch (e) {
      debugPrint("❌ Fetch vehicles error: $e");
      return [];
    }
  }

  // ================= GPS TRACKING =================

  /// Send single GPS update (for 3G/4G/5G/WiFi)
  static Future<bool> sendGpsUpdate(Map<String, dynamic> data) async {
    try {
      final timeout = _getTimeoutForNetwork();
      
      final res = await http.post(
        Uri.parse("$baseUrl/tracking/update"),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode(data),
      ).timeout(timeout);
      
      if (res.statusCode == 200) {
        debugPrint("✅ GPS update sent successfully");
        return true;
      } else {
        debugPrint("⚠️ GPS update failed: ${res.statusCode}");
        return false;
      }
    } on TimeoutException {
      debugPrint("⏱️ GPS update timeout");
      return false;
    } catch (e) {
      debugPrint("❌ Send GPS update error: $e");
      return false;
    }
  }

  /// Send batch GPS updates (for 2G networks)
  static Future<bool> sendGpsBatch(List<Map<String, dynamic>> batch) async {
    if (batch.isEmpty) {
      debugPrint("⚠️ GPS batch is empty");
      return true;
    }
    
    try {
      // Use longer timeout for 2G batch updates
      final timeout = timeout2G;
      
      debugPrint("📤 Sending GPS batch: ${batch.length} updates");
      
      final res = await http.post(
        Uri.parse("$baseUrl/tracking/batch"),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({
          'updates': batch,
          'timestamp': DateTime.now().toIso8601String(),
          'networkType': _currentNetworkType,
        }),
      ).timeout(timeout);
      
      if (res.statusCode == 200) {
        debugPrint("✅ GPS batch sent successfully");
        return true;
      } else {
        debugPrint("⚠️ GPS batch failed: ${res.statusCode}");
        return false;
      }
    } on TimeoutException {
      debugPrint("⏱️ GPS batch timeout (2G network slow)");
      return false;
    } catch (e) {
      debugPrint("❌ Send GPS batch error: $e");
      return false;
    }
  }

  // ================= NETWORK DETECTION =================

  /// Get network information (type, latency, quality)
  static Future<Map<String, dynamic>> getNetworkInfo() async {
    try {
      // First, try to get real network info from backend
      final res = await http.get(
        Uri.parse("$baseUrl/network/status"),
        headers: {"Content-Type": "application/json"},
      ).timeout(const Duration(seconds: 5));
      
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        _currentNetworkType = data['type'] ?? 'unknown';
        return data;
      }
    } catch (e) {
      debugPrint("⚠️ Network API unavailable, using fallback detection");
    }
    
    // Fallback: Simulate network detection based on latency test
    return await _detectNetworkFallback();
  }

  /// Fallback network detection using ping test
  static Future<Map<String, dynamic>> _detectNetworkFallback() async {
    try {
      // Measure latency by pinging the server
      final stopwatch = Stopwatch()..start();
      
      await http.get(
        Uri.parse("$baseUrl/health"),
      ).timeout(const Duration(seconds: 5));
      
      stopwatch.stop();
      final latency = stopwatch.elapsedMilliseconds.toDouble();
      
      // Determine network type based on latency
      String networkType;
      String quality;
      
      if (latency > 800) {
        networkType = '2g';
        quality = 'poor';
      } else if (latency > 500) {
        networkType = '2g';
        quality = 'fair';
      } else if (latency > 300) {
        networkType = '3g';
        quality = 'fair';
      } else if (latency > 150) {
        networkType = '3g';
        quality = 'good';
      } else if (latency > 80) {
        networkType = '4g';
        quality = 'good';
      } else if (latency > 40) {
        networkType = '4g';
        quality = 'excellent';
      } else if (latency > 10) {
        networkType = '5g';
        quality = 'excellent';
      } else {
        networkType = 'wifi';
        quality = 'excellent';
      }
      
      _currentNetworkType = networkType;
      
      return {
        'type': networkType,
        'latency': latency,
        'quality': quality,
        'timestamp': DateTime.now().toIso8601String(),
      };
    } catch (e) {
      debugPrint("⚠️ Network detection failed: $e");
      
      // Default to 4g if detection fails
      return {
        'type': '4g',
        'latency': 0.0,
        'quality': 'unknown',
        'timestamp': DateTime.now().toIso8601String(),
      };
    }
  }

  /// Set network type manually (for testing)
  static void setNetworkType(String type) {
    _currentNetworkType = type;
    debugPrint("📶 Network type set to: $type");
  }

  /// Get timeout duration based on current network
  static Duration _getTimeoutForNetwork() {
    switch (_currentNetworkType) {
      case '2g':
        return timeout2G;
      case '3g':
        return timeout3G;
      default:
        return defaultTimeout;
    }
  }

  // ================= ALERTS =================

  /// Fetch all alerts
  static Future<List<dynamic>> fetchAlerts() async {
    try {
      final timeout = _getTimeoutForNetwork();
      
      final res = await http.get(
        Uri.parse("$baseUrl/alerts"),
        headers: {"Content-Type": "application/json"},
      ).timeout(timeout);
      
      if (res.statusCode == 200) {
        return jsonDecode(res.body);
      }
      return [];
    } on TimeoutException {
      debugPrint("⏱️ Fetch alerts timeout");
      return [];
    } catch (e) {
      debugPrint("❌ Fetch alerts error: $e");
      return [];
    }
  }

  /// Acknowledge an alert
  static Future<bool> acknowledgeAlert(String id) async {
    try {
      final timeout = _getTimeoutForNetwork();
      
      final res = await http.put(
        Uri.parse("$baseUrl/alerts/$id/acknowledge"),
        headers: {"Content-Type": "application/json"},
      ).timeout(timeout);
      
      if (res.statusCode == 200) {
        debugPrint("✅ Alert acknowledged: $id");
        return true;
      }
      return false;
    } on TimeoutException {
      debugPrint("⏱️ Acknowledge alert timeout");
      return false;
    } catch (e) {
      debugPrint("❌ Acknowledge alert error: $e");
      return false;
    }
  }

  /// Mark alert as read
  static Future<bool> markAlertRead(String id) async {
    try {
      final timeout = _getTimeoutForNetwork();
      
      final res = await http.put(
        Uri.parse("$baseUrl/alerts/$id/read"),
        headers: {"Content-Type": "application/json"},
      ).timeout(timeout);
      
      return res.statusCode == 200;
    } catch (e) {
      debugPrint("❌ Mark alert read error: $e");
      return false;
    }
  }

  // ================= ANALYTICS =================

  /// Fetch analytics for specific vehicle
  static Future<Map<String, dynamic>> fetchVehicleAnalytics(String id) async {
    try {
      final timeout = _getTimeoutForNetwork();
      
      final res = await http.get(
        Uri.parse("$baseUrl/vehicles/$id/analytics"),
        headers: {"Content-Type": "application/json"},
      ).timeout(timeout);
      
      if (res.statusCode == 200) {
        return jsonDecode(res.body);
      }
      return {};
    } on TimeoutException {
      debugPrint("⏱️ Fetch vehicle analytics timeout");
      return {};
    } catch (e) {
      debugPrint("❌ Fetch vehicle analytics error: $e");
      return {};
    }
  }

  /// Fetch fleet-wide analytics
  static Future<Map<String, dynamic>> fetchFleetAnalytics() async {
    try {
      final timeout = _getTimeoutForNetwork();
      
      final res = await http.get(
        Uri.parse("$baseUrl/analytics/fleet"),
        headers: {"Content-Type": "application/json"},
      ).timeout(timeout);
      
      if (res.statusCode == 200) {
        return jsonDecode(res.body);
      }
      return {};
    } on TimeoutException {
      debugPrint("⏱️ Fetch fleet analytics timeout");
      return {};
    } catch (e) {
      debugPrint("❌ Fetch fleet analytics error: $e");
      return {};
    }
  }

  // ================= SYNC & OFFLINE =================

  /// Sync offline data (vehicle registrations, alerts, etc.)
  static Future<bool> syncOfflineData(List<Map<String, dynamic>> data) async {
    if (data.isEmpty) return true;
    
    try {
      final res = await http.post(
        Uri.parse("$baseUrl/sync/offline"),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({
          'data': data,
          'timestamp': DateTime.now().toIso8601String(),
        }),
      ).timeout(timeout2G);
      
      if (res.statusCode == 200) {
        debugPrint("✅ Offline data synced: ${data.length} items");
        return true;
      }
      return false;
    } catch (e) {
      debugPrint("❌ Sync offline data error: $e");
      return false;
    }
  }

  /// Check server health
  static Future<bool> checkServerHealth() async {
    try {
      final res = await http.get(
        Uri.parse("$baseUrl/health"),
      ).timeout(const Duration(seconds: 3));
      
      return res.statusCode == 200;
    } catch (e) {
      debugPrint("⚠️ Server health check failed: $e");
      return false;
    }
  }

  // ================= USER PROFILE =================

  /// Update user profile
  static Future<bool> updateUserProfile(Map<String, dynamic> data) async {
    try {
      final timeout = _getTimeoutForNetwork();
      
      final res = await http.put(
        Uri.parse("$baseUrl/user/profile"),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode(data),
      ).timeout(timeout);
      
      return res.statusCode == 200;
    } catch (e) {
      debugPrint("❌ Update user profile error: $e");
      return false;
    }
  }

  /// Get user profile
  static Future<Map<String, dynamic>> fetchUserProfile() async {
    try {
      final timeout = _getTimeoutForNetwork();
      
      final res = await http.get(
        Uri.parse("$baseUrl/user/profile"),
        headers: {"Content-Type": "application/json"},
      ).timeout(timeout);
      
      if (res.statusCode == 200) {
        return jsonDecode(res.body);
      }
      return {};
    } catch (e) {
      debugPrint("❌ Fetch user profile error: $e");
      return {};
    }
  }

  // ================= DEMO DATA (For Testing) =================

  /// Get demo vehicles (when backend is unavailable)
  static List<Map<String, dynamic>> getDemoVehicles() {
    return [
      {
        'id': 'V001',
        'name': 'Truck Alpha',
        'type': 'truck',
        'lat': 27.1767,
        'lng': 78.0081,
        'status': 'moving',
        'speed': 65.0,
        'heading': 90.0,
        'fuel': 75.0,
        'batteryLevel': 90,
        'vehicleReg': 'UP32AB1234',
        'location': 'Agra Highway',
        'isLive': true,
        'lastUpdate': DateTime.now().toIso8601String(),
      },
      {
        'id': 'V002',
        'name': 'Van Beta',
        'type': 'car',
        'lat': 27.1867,
        'lng': 78.0181,
        'status': 'idle',
        'speed': 0.0,
        'heading': 180.0,
        'fuel': 45.0,
        'batteryLevel': 75,
        'vehicleReg': 'UP32CD5678',
        'location': 'Parking Lot A',
        'isLive': false,
        'lastUpdate': DateTime.now().subtract(Duration(hours: 1)).toIso8601String(),
      },
      {
        'id': 'V003',
        'name': 'Bike Gamma',
        'type': 'bike',
        'lat': 27.1667,
        'lng': 77.9981,
        'status': 'moving',
        'speed': 45.0,
        'heading': 270.0,
        'fuel': 90.0,
        'batteryLevel': 95,
        'vehicleReg': 'UP32EF9012',
        'location': 'City Center',
        'isLive': true,
        'lastUpdate': DateTime.now().toIso8601String(),
      },
    ];
  }

  /// Get demo alerts (when backend is unavailable)
  static List<Map<String, dynamic>> getDemoAlerts() {
    return [
      {
        'id': 'A001',
        'vehicleId': 'V001',
        'vehicleName': 'Truck Alpha',
        'vehicleReg': 'UP32AB1234',
        'title': '🚨 Overspeed Alert',
        'message': 'Truck Alpha is going 85 km/h (limit: 80 km/h)',
        'type': 'overspeed',
        'priority': 'critical',
        'isRead': false,
        'isAcknowledged': false,
        'timestamp': DateTime.now().toIso8601String(),
        'latitude': 27.1767,
        'longitude': 78.0081,
        'speed': 85.0,
      },
      {
        'id': 'A002',
        'vehicleId': 'V002',
        'vehicleName': 'Van Beta',
        'vehicleReg': 'UP32CD5678',
        'title': '⛽ Low Fuel Warning',
        'message': 'Van Beta fuel level is 15%',
        'type': 'lowFuel',
        'priority': 'medium',
        'isRead': false,
        'isAcknowledged': false,
        'timestamp': DateTime.now().subtract(Duration(minutes: 30)).toIso8601String(),
        'latitude': 27.1867,
        'longitude': 78.0181,
      },
    ];
  }
}
