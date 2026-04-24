// lib/services/socket_service.dart
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socket_io_client/socket_io_client.dart' as sio;

import '../models/vehicle_model.dart';
import '../models/alert_model.dart';
import '../config/server_config.dart';

class SocketService {
  static final SocketService _i = SocketService._();
  factory SocketService() => _i;
  SocketService._();

  static String get _url => ServerConfig.serverUrl;

  sio.Socket? _socket;
  bool   _connected      = false;
  bool   _isReconnecting = false;
  int    _retryCount     = 0;
  Timer? _retryTimer;

  // ── Callbacks ──────────────────────────────────────────────────────────────
  void Function(List<VehicleModel>)?           onInitialData;
  void Function(Map<String, dynamic>)?         onVehicleMovement;
  void Function(AlertModel)?                   onNewAlert;
  void Function(String imei, String protocol)? onDeviceOnline;
  void Function(String imei)?                  onDeviceOffline;
  void Function(bool, String?)?                onConnectionChange;

  bool get isConnected => _connected;
  void initialize() {}

  Future<void> connect() async {
    if (_connected && _socket?.connected == true) return;

    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('nviq_token') ?? '';

    debugPrint('🔌 Socket connecting to: $_url');

    _socket ??= sio.io(
      _url,
      sio.OptionBuilder()
          .setTransports(['websocket', 'polling'])
          .disableAutoConnect()
          .setTimeout(30000)
          .setReconnectionDelay(2000)
          .setReconnectionDelayMax(10000)
          .setReconnectionAttempts(10)
          .setAuth({'token': token})
          .setExtraHeaders({'Authorization': 'Bearer $token'})
          .build(),
    );

    _registerEvents();
    _socket!.connect();
  }

  void _registerEvents() {
    final s = _socket!;

    s.onConnect((_) {
      _connected      = true;
      _isReconnecting = false;
      _retryCount     = 0;
      _retryTimer?.cancel();
      debugPrint('🟢 Socket connected to $_url (id: ${s.id})');
      onConnectionChange?.call(true, null);
      s.emit('requestInitialData');
    });

    s.onDisconnect((reason) {
      _connected = false;
      debugPrint('🔴 Socket disconnected: $reason');
      onConnectionChange?.call(false, reason?.toString());
      if (reason != 'io client disconnect') _scheduleRetry();
    });

    s.onConnectError((err) {
      _connected = false;
      debugPrint('❌ Socket connect error: $err');
      debugPrint('   Tried URL: $_url');
      onConnectionChange?.call(false, err.toString());
      _scheduleRetry();
    });

    // ── All vehicles on connect ────────────────────────────────────────────
    s.on('initialData', (data) {
      try {
        if (data is! List) return;
        final vehicles = data
            .whereType<Map<String, dynamic>>()
            .map(_norm)
            .map((m) {
              try { return VehicleModel.fromMap(m); }
              catch (_) { return null; }
            })
            .whereType<VehicleModel>()
            .where((v) => v.id.isNotEmpty)
            .toList();
        debugPrint('📦 initialData: ${vehicles.length} vehicles');
        onInitialData?.call(vehicles);
      } catch (e) {
        debugPrint('initialData parse error: $e');
      }
    });

    // ── Live GPS position update ───────────────────────────────────────────
    s.on('vehicleMovement', (data) {
      try {
        if (data is! Map) return;
        final map = Map<String, dynamic>.from(data as Map);

        debugPrint('🚗 RAW vehicleMovement: '
            'id=${map['id'] ?? map['vehicleId']} '
            'lat=${map['lat'] ?? map['latitude']} '
            'lng=${map['lng'] ?? map['longitude']} '
            'speed=${map['speed']}');

        if (!map.containsKey('id')) {
          map['id'] = map['vehicleId']?.toString()
              ?? map['_id']?.toString()
              ?? '';
        }

        final normalised = _norm(map);

        // ✅ Only forward if coordinates are valid
        final lat = normalised['lat'] as double?;
        final lng = normalised['lng'] as double?;
        if (lat == null || lng == null) {
          debugPrint('⚠️ Skipping movement — no valid coords');
          return;
        }
        if (lat == 0.0 && lng == 0.0) {
          debugPrint('⚠️ Skipping movement — zero coords');
          return;
        }

        onVehicleMovement?.call(normalised);
      } catch (e) {
        debugPrint('vehicleMovement error: $e');
      }
    });

    // ── Alerts ────────────────────────────────────────────────────────────
    s.on('newAlert', (data) {
      try {
        if (data is! Map) return;
        final map = Map<String, dynamic>.from(data as Map);
        if (!map.containsKey('id')) {
          map['id'] = map['_id']?.toString() ?? '';
        }
        onNewAlert?.call(AlertModel.fromJson(map));
      } catch (e) {
        debugPrint('newAlert error: $e');
      }
    });

    // ── Device online/offline ─────────────────────────────────────────────
    s.on('deviceOnline', (data) {
      if (data is! Map) return;
      final imei     = data['imei']?.toString()     ?? '';
      final protocol = data['protocol']?.toString() ?? 'GT06';
      debugPrint('📡 Device online: IMEI $imei ($protocol)');
      if (imei.isNotEmpty) onDeviceOnline?.call(imei, protocol);
    });

    s.on('deviceOffline', (data) {
      if (data is! Map) return;
      final imei = data['imei']?.toString() ?? '';
      debugPrint('📴 Device offline: IMEI $imei');
      if (imei.isNotEmpty) onDeviceOffline?.call(imei);
    });

    // ── Vehicle CRUD events ───────────────────────────────────────────────
    s.on('vehicleAdded',   (d) => _fwd(d, 'added'));
    s.on('vehicleUpdated', (d) => _fwd(d, 'updated'));
    s.on('vehicleRemoved', (d) => _fwd(d, 'removed'));
  }

  void _fwd(dynamic data, String event) {
    try {
      if (data is! Map) return;
      final map = Map<String, dynamic>.from(data as Map);
      map['_socketEvent'] = event;
      if (!map.containsKey('id')) {
        map['id'] = map['vehicleId']?.toString() ?? '';
      }
      onVehicleMovement?.call(_norm(map));
    } catch (_) {}
  }

  void _scheduleRetry() {
    if (_isReconnecting || _retryCount >= 10) return;
    _isReconnecting = true;
    _retryCount++;
    final delaySec = math.min(
        2 * math.pow(2, _retryCount - 1).toInt(), 30);
    debugPrint('⏳ Reconnecting in ${delaySec}s (attempt $_retryCount)');
    _retryTimer?.cancel();
    _retryTimer = Timer(Duration(seconds: delaySec), () {
      if (!_connected) {
        _socket?.connect();
        _isReconnecting = false;
      }
    });
  }

  void disconnect() {
    _retryTimer?.cancel();
    _socket?.disconnect();
    _connected      = false;
    _isReconnecting = false;
  }

  void dispose() {
    disconnect();
    _socket?.offAny();
    _socket?.dispose();
    _socket         = null;
    _retryTimer?.cancel();
    onInitialData      = null;
    onVehicleMovement  = null;
    onNewAlert         = null;
    onDeviceOnline     = null;
    onDeviceOffline    = null;
    onConnectionChange = null;
  }

  // ── Normalize field names ─────────────────────────────────────────────────
  // ✅ FIXED: null fallback instead of hardcoded Delhi coords (28.6139, 77.2090)
  // ✅ Outputs both lat/lng AND latitude/longitude for compatibility
  Map<String, dynamic> _norm(Map<String, dynamic> m) {
    final double? lat =
        ((m['lat'] ?? m['latitude']) as num?)?.toDouble();
    final double? lng =
        ((m['lng'] ?? m['longitude']) as num?)?.toDouble();

    return {
      ...m,
      'id':          (m['id'] ?? m['_id'] ?? m['vehicleId'] ?? '').toString(),
      'lat':         lat,
      'lng':         lng,
      'latitude':    lat,
      'longitude':   lng,
      'driverName':  m['driverName']  ?? m['pocName'],
      'driverPhone': m['driverPhone'] ?? m['pocContact'],
      'timestamp':   m['timestamp']   ?? m['lastUpdate'],
      'gps':         m['gps']         ?? m['gpsSignal'] ?? true,
      'gpsSignal':   m['gps']         ?? m['gpsSignal'] ?? true,
    };
  }
}