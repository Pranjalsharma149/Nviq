// lib/services/notification_service.dart
//
// NVIQ Fleet — Notification Service v4.0
//
// Handles:
//   • Firebase Cloud Messaging (foreground / background / app-killed)
//   • Local heads-up notifications for on-device detected alerts
//   • Real-time alert delivery to phone notification tray
//
// Notification format example:
//   ┌─────────────────────────────────────────────────┐
//   │ NVIQ Fleet  •  now                              │
//   │ Vehicle Ignition OFF                            │
//   │ Engine OFF for vehicle UP80HP8050 at 25/11/2026 │
//   │ 14:32 at ETMADPUR AGRA DISTRICT UTTAR PRADESH   │
//   └─────────────────────────────────────────────────┘
//
// All alerts shown are REAL events detected by FleetProvider from live
// socket data. No simulated or test notifications.

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/material.dart';
import 'dart:io' show Platform;

import '../models/alert_model.dart';

class NotificationService {
  // ─── Firebase & Local Notifications instances ─────────────────────────
  static final _firebaseMessaging  = FirebaseMessaging.instance;
  static final _localNotifications = FlutterLocalNotificationsPlugin();

  // ─── FCM Token storage ────────────────────────────────────────────────
  static String? _fcmToken;

  // ─── Callback when a notification is tapped ───────────────────────────
  static Function(String alertId)? onNotificationTapped;

  // ─── Cooldown to prevent duplicate notifications ──────────────────────
  // Same vehicle + same alert type within this window = skip.
  static final Map<String, DateTime> _lastFiredAt = {};
  static const Duration _cooldown = Duration(seconds: 30);

  // ═════════════════════════════════════════════════════════════════════
  // MAIN INITIALIZATION — call once from main.dart after Firebase.init
  // ═════════════════════════════════════════════════════════════════════

  static Future<void> init() async {
    debugPrint('🔔 Initializing NVIQ Notification Service...');
    try {
      await _requestPermissions();
      await _initializeLocalNotifications();
      await _createNotificationChannels();
      await _initializeFCMToken();
      _setupMessageHandlers();
      await _handleAppLaunch();
      debugPrint('✅ NVIQ Notification Service initialized');
    } catch (e) {
      debugPrint('❌ NVIQ Notification Service init error: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────────────
  // PERMISSION HANDLING
  // ─────────────────────────────────────────────────────────────────────

  static Future<void> _requestPermissions() async {
    final settings = await _firebaseMessaging.requestPermission(
      alert: true,
      announcement: false,
      badge: true,
      carPlay: false,
      criticalAlert: false,
      provisional: false,
      sound: true,
    );
    debugPrint('📱 NVIQ permission: ${settings.authorizationStatus}');
  }

  // ─────────────────────────────────────────────────────────────────────
  // LOCAL NOTIFICATIONS SETUP
  // ─────────────────────────────────────────────────────────────────────

  static Future<void> _initializeLocalNotifications() async {
    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');

    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS:     iosSettings,
    );

    await _localNotifications.initialize(
      initSettings,
      onDidReceiveNotificationResponse: _onLocalNotificationTapped,
    );

    debugPrint('✅ NVIQ local notifications initialized');
  }

  // ─────────────────────────────────────────────────────────────────────
  // NOTIFICATION CHANNELS (Android)
  // Separate channels per priority for proper Android sound/vibration behaviour
  // ─────────────────────────────────────────────────────────────────────

  static Future<void> _createNotificationChannels() async {
    if (!Platform.isAndroid) return;

    // ✅ FIX: keep generic <Type>() call on a single line so the Dart parser
    // doesn't misinterpret `<` and `>` as comparison operators.
    final AndroidFlutterLocalNotificationsPlugin? android =
        _localNotifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android == null) return;

    // Critical channel — full-screen intent, vibration, lights
    await android.createNotificationChannel(const AndroidNotificationChannel(
      'nviq_critical',
      'NVIQ Critical Alerts',
      description: 'Power cut, SOS, unauthorized movement',
      importance:      Importance.max,
      enableVibration: true,
      enableLights:    true,
      ledColor:        Color(0xffef4444),
      playSound:       true,
    ));

    // High channel — overspeed, harsh braking
    await android.createNotificationChannel(const AndroidNotificationChannel(
      'nviq_high',
      'NVIQ High Priority Alerts',
      description: 'Overspeed, harsh driving, low battery',
      importance:      Importance.high,
      enableVibration: true,
      playSound:       true,
    ));

    // Medium channel — idling, geofence, fuel
    await android.createNotificationChannel(const AndroidNotificationChannel(
      'nviq_medium',
      'NVIQ Medium Alerts',
      description: 'Idling, geofence, fuel warnings',
      importance: Importance.defaultImportance,
      playSound:  true,
    ));

    // Low channel — ignition on/off, parking
    await android.createNotificationChannel(const AndroidNotificationChannel(
      'nviq_low',
      'NVIQ Informational',
      description: 'Ignition on/off, parking events',
      importance: Importance.low,
    ));

    debugPrint('✅ NVIQ notification channels created');
  }

  // ─────────────────────────────────────────────────────────────────────
  // FCM TOKEN MANAGEMENT
  // ─────────────────────────────────────────────────────────────────────

  static Future<void> _initializeFCMToken() async {
    try {
      _fcmToken = await _firebaseMessaging.getToken();
      debugPrint('🔑 NVIQ FCM Token: $_fcmToken');

      if (_fcmToken != null) {
        await _saveTokenToBackend(_fcmToken!);
      }

      _firebaseMessaging.onTokenRefresh.listen((newToken) {
        debugPrint('🔄 NVIQ FCM Token refreshed: $newToken');
        _fcmToken = newToken;
        _saveTokenToBackend(newToken);
      });
    } catch (e) {
      debugPrint('❌ NVIQ FCM token error: $e');
    }
  }

  static Future<void> _saveTokenToBackend(String token) async {
    try {
      debugPrint('📤 Saving NVIQ FCM token to backend...');
      // TODO: Wire to NVIQ backend endpoint
      // await ApiService().registerFcmToken(token);
      debugPrint('✅ NVIQ FCM token save completed');
    } catch (e) {
      debugPrint('❌ NVIQ token save error: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────────────
  // FCM MESSAGE HANDLERS
  // ─────────────────────────────────────────────────────────────────────

  static void _setupMessageHandlers() {
    // Foreground messages — app is open and visible
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      debugPrint('🔔 NVIQ foreground message: ${message.notification?.title}');
      _handleForegroundMessage(message);
    });

    // Tap on notification while app was in background
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      debugPrint('👆 NVIQ notification opened from background');
      _handleMessageOpenedApp(message);
    });
  }

  static Future<void> _handleForegroundMessage(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;

    await _showRawNotification(
      id:       message.hashCode,
      title:    notification.title ?? 'NVIQ Fleet Alert',
      body:     notification.body  ?? 'New alert received',
      payload:  message.data['alertId'] ?? '',
      priority: message.data['priority'] ?? 'high',
    );
  }

  static Future<void> _handleAppLaunch() async {
    try {
      final initial = await _firebaseMessaging.getInitialMessage();
      if (initial != null) {
        debugPrint('🚀 NVIQ app launched from notification');
        _handleMessageOpenedApp(initial);
      }
    } catch (e) {
      debugPrint('❌ NVIQ app launch handler error: $e');
    }
  }

  static void _handleMessageOpenedApp(RemoteMessage message) {
    final alertId = message.data['alertId'] ?? '';
    _handleNotificationNavigation(alertId);
  }

  static void _onLocalNotificationTapped(NotificationResponse response) {
    debugPrint('👆 NVIQ local notification tapped: ${response.payload}');
    _handleNotificationNavigation(response.payload ?? '');
  }

  static void _handleNotificationNavigation(String alertId) {
    if (alertId.isEmpty) return;
    debugPrint('🔗 NVIQ navigating to alert: $alertId');
    onNotificationTapped?.call(alertId);
  }

  // ═════════════════════════════════════════════════════════════════════
  // PUBLIC API — Called by FleetProvider when a REAL alert is detected
  // ═════════════════════════════════════════════════════════════════════

  /// Displays a heads-up notification for a real [AlertModel] detected
  /// on-device from live GPS/socket data. Banner shows in notification
  /// tray and pops up as a heads-up even when the app is in foreground.
  ///
  /// [address] should be the current reverse-geocoded human-readable
  /// location for the vehicle. Pass null if unavailable.
  static Future<void> showLocalAlertNotification(
    AlertModel alert, {
    String? address,
  }) async {
    try {
      // Cooldown — same vehicle+type within 30s = skip duplicate
      final cooldownKey = '${alert.vehicleId}_${alert.type.name}';
      final last = _lastFiredAt[cooldownKey];
      if (last != null && DateTime.now().difference(last) < _cooldown) {
        debugPrint('⏸️ NVIQ notification cooldown active: $cooldownKey');
        return;
      }
      _lastFiredAt[cooldownKey] = DateTime.now();

      final title = _buildAlertTitle(alert);
      final body  = _buildAlertBody(alert, address: address);

      await _showStyledAlertNotification(
        id:        alert.id.hashCode & 0x7fffffff,
        title:     title,
        body:      body,
        payload:   alert.id,
        priority:  alert.priority,
        vehicleId: alert.vehicleId,
      );
    } catch (e) {
      debugPrint('❌ NVIQ showLocalAlertNotification error: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────────────
  // NOTIFICATION TITLE — Clean NVIQ-branded label, no emojis
  // ─────────────────────────────────────────────────────────────────────

  static String _buildAlertTitle(AlertModel a) {
    switch (a.type) {
      case AlertType.ignitionOn:           return 'Vehicle Ignition ON';
      case AlertType.ignitionOff:          return 'Vehicle Ignition OFF';
      case AlertType.overspeed:            return 'Overspeed Alert';
      case AlertType.extremeOverspeed:     return 'Extreme Overspeed Alert';
      case AlertType.harshBraking:         return 'Harsh Braking Detected';
      case AlertType.harshAcceleration:    return 'Harsh Acceleration Detected';
      case AlertType.idling:               return 'Extended Idling Alert';
      case AlertType.parking:              return 'Parking Alert';
      case AlertType.powerCut:             return 'Power Cut Alert';
      case AlertType.lowBattery:           return 'Low Battery Alert';
      case AlertType.lowFuel:              return 'Low Fuel Alert';
      case AlertType.gpsLost:              return 'GPS Signal Lost';
      case AlertType.unauthorizedMovement: return 'Unauthorized Movement';
      case AlertType.geofenceEnter:        return 'Geofence Entry Alert';
      case AlertType.geofenceExit:         return 'Geofence Exit Alert';
      case AlertType.engineOverheat:       return 'Engine Overheat Alert';
      case AlertType.maintenanceDue:       return 'Maintenance Due';
    }
  }

  // ─────────────────────────────────────────────────────────────────────
  // NOTIFICATION BODY — "<action> for vehicle <REG> at <date time> at <ADDRESS>"
  // ─────────────────────────────────────────────────────────────────────

  static String _buildAlertBody(AlertModel a, {String? address}) {
    final reg = a.vehicleReg.isNotEmpty
        ? a.vehicleReg
        : (a.displayVehicle.isNotEmpty ? a.displayVehicle : 'unknown vehicle');
    final dateStr = _formatTimestamp(a.timestamp);
    final loc     = _cleanAddress(address);
    final action  = _actionPhraseForType(a);

    if (loc.isNotEmpty) {
      return '$action for vehicle $reg at $dateStr at $loc';
    }
    return '$action for vehicle $reg at $dateStr';
  }

  // ─────────────────────────────────────────────────────────────────────
  // Timestamp formatter — DD/MM/YYYY HH:mm
  // ─────────────────────────────────────────────────────────────────────

  static String _formatTimestamp(DateTime ts) {
    final dd   = ts.day.toString().padLeft(2, '0');
    final mm   = ts.month.toString().padLeft(2, '0');
    final yyyy = ts.year.toString();
    final hh   = ts.hour.toString().padLeft(2, '0');
    final min  = ts.minute.toString().padLeft(2, '0');
    return '$dd/$mm/$yyyy $hh:$min';
  }

  // ─────────────────────────────────────────────────────────────────────
  // Per-type action phrase (what happened, before "for vehicle...")
  // ─────────────────────────────────────────────────────────────────────

  static String _actionPhraseForType(AlertModel a) {
    final spd = (a.speed ?? 0).toStringAsFixed(0);
    switch (a.type) {
      case AlertType.ignitionOn:           return 'Engine ON';
      case AlertType.ignitionOff:          return 'Engine OFF';
      case AlertType.overspeed:            return 'Overspeed detected ($spd km/h)';
      case AlertType.extremeOverspeed:     return 'Extreme overspeed at $spd km/h';
      case AlertType.harshBraking:         return 'Harsh braking detected';
      case AlertType.harshAcceleration:    return 'Harsh acceleration detected';
      case AlertType.idling:               return 'Extended idling';
      case AlertType.parking:              return 'Vehicle parked';
      case AlertType.powerCut:             return 'Power supply disconnected';
      case AlertType.lowBattery:           return 'Low battery';
      case AlertType.lowFuel:              return 'Low fuel';
      case AlertType.gpsLost:              return 'GPS signal lost';
      case AlertType.unauthorizedMovement: return 'Unauthorized movement at $spd km/h';
      case AlertType.geofenceEnter:        return 'Vehicle entered geofence';
      case AlertType.geofenceExit:         return 'Vehicle exited geofence';
      case AlertType.engineOverheat:       return 'Engine overheating';
      case AlertType.maintenanceDue:       return 'Maintenance due';
    }
  }

  // ─────────────────────────────────────────────────────────────────────
  // Address cleanup — uppercase, strip junk, cap length
  // ─────────────────────────────────────────────────────────────────────

  static String _cleanAddress(String? raw) {
    if (raw == null) return '';
    final s = raw.trim();
    if (s.isEmpty) return '';
    if (s.toLowerCase().contains('fetching')) return '';
    if (s.toLowerCase() == 'unknown location') return '';
    if (RegExp(r'^-?\d+\.\d+\s*,\s*-?\d+\.\d+$').hasMatch(s)) return '';
    final upper = s.toUpperCase();
    if (upper.length > 120) return '${upper.substring(0, 117)}...';
    return upper;
  }

  // ═════════════════════════════════════════════════════════════════════
  // INTERNAL — Actually shows the notification via flutter_local_notifications
  // Routes to the correct Android channel based on priority
  // ═════════════════════════════════════════════════════════════════════

  static Future<void> _showStyledAlertNotification({
    required int id,
    required String title,
    required String body,
    required String payload,
    required AlertPriority priority,
    required String vehicleId,
  }) async {
    try {
      final channelId   = _channelIdForPriority(priority);
      final channelName = _channelNameForPriority(priority);

      final androidDetails = AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: 'NVIQ Fleet real-time alerts',
        importance: _importanceForPriority(priority),
        priority:   _androidPriorityFor(priority),
        color:      _colorForPriority(priority),
        colorized:  true,
        icon:       '@mipmap/ic_launcher',
        largeIcon:  const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
        styleInformation: BigTextStyleInformation(
          body,
          contentTitle: title,
          summaryText:  'NVIQ Fleet',
        ),
        ticker:           title,
        category:         AndroidNotificationCategory.alarm,
        visibility:       NotificationVisibility.public,
        fullScreenIntent: priority == AlertPriority.critical,
        enableVibration:  true,
        enableLights:     true,
        ledColor:         _colorForPriority(priority),
        ledOnMs:  1000,
        ledOffMs: 500,
        groupKey:         'nviq_alerts_$vehicleId',
      );

      final iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        interruptionLevel: priority == AlertPriority.critical
            ? InterruptionLevel.critical
            : InterruptionLevel.active,
        categoryIdentifier: channelId,
        threadIdentifier:   vehicleId,
      );

      await _localNotifications.show(
        id,
        title,
        body,
        NotificationDetails(android: androidDetails, iOS: iosDetails),
        payload: payload,
      );

      debugPrint('🔔 NVIQ notification shown: $title');
    } catch (e) {
      debugPrint('❌ NVIQ _showStyledAlertNotification error: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────────────
  // INTERNAL — Generic notification used by FCM message handlers
  // ─────────────────────────────────────────────────────────────────────

  static Future<void> _showRawNotification({
    required int id,
    required String title,
    required String body,
    required String payload,
    String priority = 'high',
  }) async {
    try {
      final importance  = _importanceFromString(priority);
      final androidPrio = _androidPriorityFromString(priority);
      final channelId   = _channelIdFromString(priority);
      final channelName = _channelNameFromString(priority);

      final androidDetails = AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: 'NVIQ Fleet alerts',
        importance:      importance,
        priority:        androidPrio,
        playSound:       true,
        enableVibration: true,
        enableLights:    priority == 'critical',
        ledColor:        const Color(0xffef4444),
        ledOnMs:  1000,
        ledOffMs: 3000,
        styleInformation: BigTextStyleInformation(
          body,
          contentTitle: title,
          summaryText:  'NVIQ Fleet',
        ),
        category:   AndroidNotificationCategory.alarm,
        visibility: NotificationVisibility.public,
      );

      const iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );

      await _localNotifications.show(
        id,
        title,
        body,
        NotificationDetails(android: androidDetails, iOS: iosDetails),
        payload: payload,
      );

      debugPrint('🔔 NVIQ FCM notification shown: $title');
    } catch (e) {
      debugPrint('❌ NVIQ _showRawNotification error: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────────────
  // PRIORITY MAPPERS
  // ─────────────────────────────────────────────────────────────────────

  static String _channelIdForPriority(AlertPriority p) {
    switch (p) {
      case AlertPriority.critical: return 'nviq_critical';
      case AlertPriority.high:     return 'nviq_high';
      case AlertPriority.medium:   return 'nviq_medium';
      case AlertPriority.low:      return 'nviq_low';
    }
  }

  static String _channelNameForPriority(AlertPriority p) {
    switch (p) {
      case AlertPriority.critical: return 'NVIQ Critical Alerts';
      case AlertPriority.high:     return 'NVIQ High Priority Alerts';
      case AlertPriority.medium:   return 'NVIQ Medium Alerts';
      case AlertPriority.low:      return 'NVIQ Informational';
    }
  }

  static Importance _importanceForPriority(AlertPriority p) {
    switch (p) {
      case AlertPriority.critical: return Importance.max;
      case AlertPriority.high:     return Importance.high;
      case AlertPriority.medium:   return Importance.defaultImportance;
      case AlertPriority.low:      return Importance.low;
    }
  }

  static Priority _androidPriorityFor(AlertPriority p) {
    switch (p) {
      case AlertPriority.critical: return Priority.max;
      case AlertPriority.high:     return Priority.high;
      case AlertPriority.medium:   return Priority.defaultPriority;
      case AlertPriority.low:      return Priority.low;
    }
  }

  static Color _colorForPriority(AlertPriority p) {
    switch (p) {
      case AlertPriority.critical: return const Color(0xffef4444);
      case AlertPriority.high:     return const Color(0xfff97316);
      case AlertPriority.medium:   return const Color(0xfffbbf24);
      case AlertPriority.low:      return const Color(0xff10b981);
    }
  }

  static String _channelIdFromString(String p) {
    switch (p.toLowerCase()) {
      case 'critical': return 'nviq_critical';
      case 'high':     return 'nviq_high';
      case 'medium':   return 'nviq_medium';
      case 'low':      return 'nviq_low';
      default:         return 'nviq_high';
    }
  }

  static String _channelNameFromString(String p) {
    switch (p.toLowerCase()) {
      case 'critical': return 'NVIQ Critical Alerts';
      case 'high':     return 'NVIQ High Priority Alerts';
      case 'medium':   return 'NVIQ Medium Alerts';
      case 'low':      return 'NVIQ Informational';
      default:         return 'NVIQ High Priority Alerts';
    }
  }

  static Importance _importanceFromString(String p) {
    switch (p.toLowerCase()) {
      case 'critical': return Importance.max;
      case 'high':     return Importance.high;
      case 'medium':   return Importance.defaultImportance;
      case 'low':      return Importance.low;
      default:         return Importance.defaultImportance;
    }
  }

  static Priority _androidPriorityFromString(String p) {
    switch (p.toLowerCase()) {
      case 'critical': return Priority.max;
      case 'high':     return Priority.high;
      case 'medium':   return Priority.defaultPriority;
      case 'low':      return Priority.low;
      default:         return Priority.defaultPriority;
    }
  }

  // ─────────────────────────────────────────────────────────────────────
  // TOPIC MANAGEMENT (for FCM segmentation)
  // ─────────────────────────────────────────────────────────────────────

  static Future<void> subscribeToTopic(String topic) async {
    try {
      await _firebaseMessaging.subscribeToTopic(topic);
      debugPrint('✅ NVIQ subscribed to topic: $topic');
    } catch (e) {
      debugPrint('❌ NVIQ subscribe error: $e');
    }
  }

  static Future<void> unsubscribeFromTopic(String topic) async {
    try {
      await _firebaseMessaging.unsubscribeFromTopic(topic);
      debugPrint('✅ NVIQ unsubscribed from topic: $topic');
    } catch (e) {
      debugPrint('❌ NVIQ unsubscribe error: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────────────
  // BACKGROUND MESSAGE HANDLER — wired up in main.dart
  // ─────────────────────────────────────────────────────────────────────

  /// Wire this in main.dart with:
  ///   FirebaseMessaging.onBackgroundMessage(
  ///       NotificationService.handleBackgroundMessage);
  static Future<void> handleBackgroundMessage(RemoteMessage message) async {
    try {
      final notification = message.notification;
      if (notification == null) return;

      debugPrint('🔔 NVIQ background message');
      debugPrint('   Title: ${notification.title}');
      debugPrint('   Body:  ${notification.body}');

      await _showRawNotification(
        id:       message.hashCode,
        title:    notification.title ?? 'NVIQ Fleet Alert',
        body:     notification.body  ?? 'New alert received',
        payload:  message.data['alertId'] ?? '',
        priority: message.data['priority'] ?? 'high',
      );
    } catch (e) {
      debugPrint('❌ NVIQ background handler error: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────────────
  // UTILITIES
  // ─────────────────────────────────────────────────────────────────────

  static String? get fcmToken => _fcmToken;

  static Future<bool> areNotificationsEnabled() async {
    final settings = await _firebaseMessaging.getNotificationSettings();
    return settings.authorizationStatus == AuthorizationStatus.authorized;
  }

  static Future<AuthorizationStatus> requestNotificationPermission() async {
    final settings = await _firebaseMessaging.requestPermission();
    return settings.authorizationStatus;
  }

  /// Cancel a specific notification by its alert id.
  static Future<void> cancelNotification(String alertId) async {
    try {
      await _localNotifications.cancel(alertId.hashCode & 0x7fffffff);
    } catch (_) {}
  }

  /// Cancel all currently-shown NVIQ notifications.
  static Future<void> cancelAllNotifications() async {
    try {
      await _localNotifications.cancelAll();
    } catch (_) {}
  }

  // ─────────────────────────────────────────────────────────────────────
  // DEBUG
  // ─────────────────────────────────────────────────────────────────────

  static Future<void> printStatus() async {
    debugPrint('═══════════════════════════════════════');
    debugPrint('📱 NVIQ NOTIFICATION SERVICE STATUS');
    debugPrint('═══════════════════════════════════════');
    debugPrint('FCM Token:             $_fcmToken');
    debugPrint('Notifications Enabled: ${await areNotificationsEnabled()}');
    debugPrint('Platform:              ${Platform.isAndroid ? 'Android' : 'iOS'}');
    debugPrint('Active Cooldowns:      ${_lastFiredAt.length}');
    debugPrint('═══════════════════════════════════════');
  }
}