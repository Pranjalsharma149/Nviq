// lib/services/vehicle_service.dart

import 'package:http/http.dart' as http;
import 'dart:convert';
import '../config/server_config.dart';
import 'api_service.dart';

class VehicleService {
  static const String _baseUrl = '${ServerConfig.serverUrl}/api/vehicles';

  // ── Register new vehicle ──────────────────────────────────────────────────
  static Future<Map<String, dynamic>> registerVehicle({
    required String name,
    required String registrationNumber,
    String? chassisNumber,
    String? deviceId,
  }) async {
    try {
      final token = await ApiService.getToken();
      
      final response = await http.post(
        Uri.parse('$_baseUrl/register'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'name': name,
          'registrationNumber': registrationNumber,
          'chassisNumber': chassisNumber,
          'deviceId': deviceId,
        }),
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 201 || response.statusCode == 200) {
        return jsonDecode(response.body);
      } else {
        final error = jsonDecode(response.body);
        return {
          'success': false,
          'message': error['message'] ?? 'Failed to register vehicle',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Error: $e',
      };
    }
  }

  // ── Get all vehicles for user ─────────────────────────────────────────────
  static Future<Map<String, dynamic>> getVehicles() async {
    try {
      final token = await ApiService.getToken();
      
      final response = await http.get(
        Uri.parse(_baseUrl),
        headers: {
          'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      } else {
        return {
          'success': false,
          'message': 'Failed to fetch vehicles',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Error: $e',
      };
    }
  }

  // ── Get single vehicle ────────────────────────────────────────────────────
  static Future<Map<String, dynamic>> getVehicle(String vehicleId) async {
    try {
      final token = await ApiService.getToken();
      
      final response = await http.get(
        Uri.parse('$_baseUrl/$vehicleId'),
        headers: {
          'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      } else {
        return {
          'success': false,
          'message': 'Vehicle not found',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Error: $e',
      };
    }
  }

  // ── Update vehicle ───────────────────────────────────────────────────────
  static Future<Map<String, dynamic>> updateVehicle(
    String vehicleId, {
    String? name,
    String? pocName,
    String? pocContact,
    int? speedLimit,
    String? status,
  }) async {
    try {
      final token = await ApiService.getToken();
      
      final body = <String, dynamic>{};
      if (name != null) body['name'] = name;
      if (pocName != null) body['pocName'] = pocName;
      if (pocContact != null) body['pocContact'] = pocContact;
      if (speedLimit != null) body['speedLimit'] = speedLimit;
      if (status != null) body['status'] = status;

      final response = await http.put(
        Uri.parse('$_baseUrl/$vehicleId'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode(body),
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      } else {
        final error = jsonDecode(response.body);
        return {
          'success': false,
          'message': error['message'] ?? 'Failed to update vehicle',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Error: $e',
      };
    }
  }

  // ── Delete vehicle ───────────────────────────────────────────────────────
  static Future<Map<String, dynamic>> deleteVehicle(String vehicleId) async {
    try {
      final token = await ApiService.getToken();
      
      final response = await http.delete(
        Uri.parse('$_baseUrl/$vehicleId'),
        headers: {
          'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      } else {
        return {
          'success': false,
          'message': 'Failed to delete vehicle',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Error: $e',
      };
    }
  }

  // ── Get fleet summary ─────────────────────────────────────────────────────
  static Future<Map<String, dynamic>> getFleetSummary() async {
    try {
      final token = await ApiService.getToken();
      
      final response = await http.get(
        Uri.parse('$_baseUrl/status/summary'),
        headers: {
          'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      } else {
        return {
          'success': false,
          'message': 'Failed to fetch summary',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'Error: $e',
      };
    }
  }
}