// lib/services/socket_service.dart
//
// Singleton Socket.IO client.
// Connects to the NVIQ Node.js server and relays real-time events
// to FleetProvider via callbacks.
//
// Events received from server:
//   'initialData'      → List<vehicle> on first connect
//   'vehicleMovement'  → { vehicleId, lat, lng, speed, heading, status,
//                          isLive, gpsSignal, lastUpdate }
//   'newAlert'         → alert document
//   'deviceOnline'     → { imei, protocol }
//
// Usage:
//   final socket = SocketService();
//   socket.onVehicleUpdate = (data) { ... };
//   socket.connect();

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as sio;

import '../models/vehicle_model.dart';
import '../models/alert_model.dart';

class SocketService {
  // ── Singleton ─────────────────────────────────────────────────────────────
  static final SocketService _instance = SocketService._internal();
  factory SocketService() => _instance;
  SocketService._internal();

  // ── Config ────────────────────────────────────────────────────────────────
  // Emulator: 10.0.2.2   |   Real device: <your-pc-LAN-ip>
  static const String _serverUrl = 'http://10.0.2.2:5000';

  late sio.Socket _socket;
  bool _initialized = false;
  bool _connected   = false;

  // ── Callbacks set by FleetProvider ────────────────────────────────────────
  /// Called with all vehicles when first connected
  void Function(List<VehicleModel>)?   onInitialData;

  /// Called for every vehicleMovement event
  void Function(Map<String, dynamic>)? onVehicleMovement;

  /// Called when a new alert arrives
  void Function(AlertModel)?           onNewAlert;

  /// Called when a GPS device comes online
  void Function(String imei, String protocol)? onDeviceOnline;

  /// Called when connection status changes
  void Function(bool connected)?       onConnectionChange;

  // ─────────────────────────────────────────────────────────────────────────
  // LIFECYCLE
  // ─────────────────────────────────────────────────────────────────────────

  sio.Socket get socket => _socket;
  bool get isConnected  => _connected;

  void connect() {
    if (_initialized) {
      if (!_connected) _socket.connect();
      return;
    }
    _initialized = true;

    _socket = sio.io(
      _serverUrl,
      sio.OptionBuilder()
          .setTransports(['websocket'])
          .enableAutoConnect()
          .enableReconnection()
          .setReconnectionAttempts(double.infinity)
          .setReconnectionDelay(3000)
          .build(),
    );

    _registerEvents();
  }

  void disconnect() {
    if (_initialized) {
      _socket.disconnect();
    }
  }

  void dispose() {
    if (_initialized) {
      _socket.dispose();
      _initialized = false;
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // EVENT REGISTRATION
  // ─────────────────────────────────────────────────────────────────────────

  void _registerEvents() {
    // ── Connection events ──────────────────────────────────────────────────
    _socket.onConnect((_) {
      _connected = true;
      debugPrint('🟢 Socket connected: ${_socket.id}');
      onConnectionChange?.call(true);
    });

    _socket.onDisconnect((_) {
      _connected = false;
      debugPrint('🔴 Socket disconnected');
      onConnectionChange?.call(false);
    });

    _socket.onConnectError((err) {
      debugPrint('⚠️ Socket connect error: $err');
      _connected = false;
      onConnectionChange?.call(false);
    });

    _socket.onError((err) {
      debugPrint('⚡ Socket error: $err');
    });

    // ── initialData: full vehicle list on fresh connect ─────────────────────
    _socket.on('initialData', (data) {
      try {
        if (data is! List) return;
        final vehicles = data.map((e) {
          final map = _normalizeVehicleMap(
              Map<String, dynamic>.from(e as Map));
          return VehicleModel.fromMap(map);
        }).toList();
        debugPrint('📦 initialData: ${vehicles.length} vehicles');
        onInitialData?.call(vehicles);
      } catch (e) {
        debugPrint('initialData parse error: $e');
      }
    });

    // ── vehicleMovement: real-time position update ──────────────────────────
    // Server emits:
    //   { vehicleId: IMEI or _id,
    //     lat, lng, speed, heading, status,
    //     isLive, gpsSignal, lastUpdate }
    _socket.on('vehicleMovement', (data) {
      try {
        if (data is! Map) return;
        final map = Map<String, dynamic>.from(data);
        onVehicleMovement?.call(map);
      } catch (e) {
        debugPrint('vehicleMovement parse error: $e');
      }
    });

    // ── newAlert ────────────────────────────────────────────────────────────
    _socket.on('newAlert', (data) {
      try {
        if (data is! Map) return;
        final map = Map<String, dynamic>.from(data);
        if (!map.containsKey('id') && map.containsKey('_id')) {
          map['id'] = map['_id'];
        }
        final alert = AlertModel.fromJson(map);
        onNewAlert?.call(alert);
      } catch (e) {
        debugPrint('newAlert parse error: $e');
      }
    });

    // ── deviceOnline ────────────────────────────────────────────────────────
    _socket.on('deviceOnline', (data) {
      try {
        if (data is! Map) return;
        final imei     = data['imei']?.toString()     ?? 'unknown';
        final protocol = data['protocol']?.toString() ?? 'unknown';
        debugPrint('📡 Device online: $imei [$protocol]');
        onDeviceOnline?.call(imei, protocol);
      } catch (e) {
        debugPrint('deviceOnline parse error: $e');
      }
    });
  }

  // ─────────────────────────────────────────────────────────────────────────
  // HELPERS
  // ─────────────────────────────────────────────────────────────────────────

  /// Normalize backend vehicle doc to match VehicleModel.fromMap() aliases
  Map<String, dynamic> _normalizeVehicleMap(Map<String, dynamic> map) {
    // _id → id
    if (!map.containsKey('id') && map.containsKey('_id')) {
      map['id'] = map['_id'];
    }
    // latitude/longitude → lat/lng (VehicleModel accepts both)
    if (!map.containsKey('lat') && map.containsKey('latitude')) {
      map['lat'] = map['latitude'];
    }
    if (!map.containsKey('lng') && map.containsKey('longitude')) {
      map['lng'] = map['longitude'];
    }
    return map;
  }

  /// Apply a vehicleMovement event to an existing VehicleModel
  static VehicleModel applyMovementUpdate(
      VehicleModel existing, Map<String, dynamic> update) {
    return existing.copyWith(
      lat:      (update['lat']  as num?)?.toDouble() ??
                (update['latitude'] as num?)?.toDouble() ?? existing.lat,
      lng:      (update['lng']  as num?)?.toDouble() ??
                (update['longitude'] as num?)?.toDouble() ?? existing.lng,
      speed:    (update['speed']   as num?)?.toDouble() ?? existing.speed,
      heading:  (update['heading'] as num?)?.toDouble() ?? existing.heading,
      status:   update['status']?.toString()     ?? existing.status,
      isLive:   update['isLive']   as bool?      ?? existing.isLive,
      gpsSignal: update['gpsSignal'] as bool?    ?? existing.gpsSignal,
      lastUpdate: update['lastUpdate'] != null
          ? DateTime.tryParse(update['lastUpdate'].toString()) ??
                DateTime.now()
          : DateTime.now(),
    );
  }
}