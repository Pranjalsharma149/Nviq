// lib/services/notification_service.dart
//
// Complete Firebase & Local Notification Service
// Handles both foreground (app open) and background (app closed) notifications

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/material.dart';
import 'dart:io' show Platform;

class NotificationService {
  // Firebase Messaging instance
  static final _firebaseMessaging = FirebaseMessaging.instance;

  // Local Notifications plugin
  static final _localNotifications = FlutterLocalNotificationsPlugin();

  // FCM Token storage
  static String? _fcmToken;

  // Callback for when notification is tapped
  static Function(String alertId)? onNotificationTapped;

  // ─────────────────────────────────────────────────────────────────────────
  // MAIN INITIALIZATION
  // ─────────────────────────────────────────────────────────────────────────
  
  /// Initialize all notification services
  /// Call this in main.dart after Firebase.initializeApp()
  static Future<void> init() async {
    debugPrint('🔔 Initializing Notification Service...');

    try {
      // Request permissions
      await _requestPermissions();

      // Initialize local notifications
      await _initializeLocalNotifications();

      // Create notification channels
      await _createNotificationChannels();

      // Get and save FCM token
      await _initializeFCMToken();

      // Listen for incoming messages
      _setupMessageHandlers();

      // Handle app launch from notification
      await _handleAppLaunch();

      debugPrint('✅ Notification Service Initialized Successfully');
    } catch (e) {
      debugPrint('❌ Error initializing Notification Service: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // PERMISSION HANDLING
  // ─────────────────────────────────────────────────────────────────────────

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

    debugPrint('📱 Notification permission status: ${settings.authorizationStatus}');
  }

  // ─────────────────────────────────────────────────────────────────────────
  // LOCAL NOTIFICATIONS SETUP
  // ─────────────────────────────────────────────────────────────────────────

  static Future<void> _initializeLocalNotifications() async {
    // Android settings
    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');

    // iOS settings
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    // Initialize
    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _localNotifications.initialize(
      initSettings,
      onDidReceiveNotificationResponse: _onLocalNotificationTapped,
    );

    debugPrint('✅ Local notifications initialized');
  }

  static Future<void> _createNotificationChannels() async {
    // Android channels
    const channel = AndroidNotificationChannel(
      'nviq_alerts',
      'NVIQ Alerts',
      description: 'Vehicle alerts from NVIQ Fleet Tracking',
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
      sound: RawResourceAndroidNotificationSound('notification'),
    );

    await _localNotifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);

    debugPrint('✅ Notification channels created');
  }

  // ─────────────────────────────────────────────────────────────────────────
  // FCM TOKEN MANAGEMENT
  // ─────────────────────────────────────────────────────────────────────────

  static Future<void> _initializeFCMToken() async {
    try {
      // Get initial token
      _fcmToken = await _firebaseMessaging.getToken();
      debugPrint('🔑 FCM Token: $_fcmToken');

      // Save to backend
      if (_fcmToken != null) {
        await _saveTokenToBackend(_fcmToken!);
      }

      // Listen for token refresh
      _firebaseMessaging.onTokenRefresh.listen((newToken) {
        debugPrint('🔄 FCM Token refreshed: $newToken');
        _fcmToken = newToken;
        _saveTokenToBackend(newToken);
      });
    } catch (e) {
      debugPrint('❌ Error getting FCM token: $e');
    }
  }

  static Future<void> _saveTokenToBackend(String token) async {
    try {
      // TODO: Replace with your actual backend endpoint
      debugPrint('📤 Saving FCM token to backend: $token');

      // Example using http package:
      // final response = await http.post(
      //   Uri.parse('https://your-backend.com/api/notifications/register'),
      //   headers: {
      //     'Content-Type': 'application/json',
      //     'Authorization': 'Bearer $authToken',
      //   },
      //   body: jsonEncode({
      //     'deviceId': deviceId,
      //     'fcmToken': token,
      //     'platform': Platform.isAndroid ? 'android' : 'ios',
      //     'appVersion': '3.0',
      //   }),
      // );
      //
      // if (response.statusCode == 200) {
      //   debugPrint('✅ Token saved successfully');
      // } else {
      //   debugPrint('❌ Failed to save token: ${response.statusCode}');
      // }

      debugPrint('✅ Token save process completed');
    } catch (e) {
      debugPrint('❌ Error saving token: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // MESSAGE HANDLERS
  // ─────────────────────────────────────────────────────────────────────────

  static void _setupMessageHandlers() {
    // Foreground messages (app is open)
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      debugPrint('🔔 Foreground message received: ${message.notification?.title}');
      _handleForegroundMessage(message);
    });

    // Background message tap (app is in background/closed)
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      debugPrint('👆 Message opened from background: ${message.notification?.title}');
      _handleMessageOpenedApp(message);
    });
  }

  /// Handle messages when app is in foreground (visible)
  static Future<void> _handleForegroundMessage(RemoteMessage message) async {
    debugPrint('📱 App is in foreground, showing notification...');

    final notification = message.notification;
    if (notification == null) return;

    // Also show in-app toast if your app supports it
    // Example: _showInAppToast(notification.title, notification.body);

    // Show local notification
    await _showLocalNotification(
      id: message.hashCode,
      title: notification.title ?? 'NVIQ Alert',
      body: notification.body ?? 'New alert received',
      payload: message.data['alertId'] ?? '',
      priority: message.data['priority'] ?? 'high',
    );
  }

  /// Handle messages when app was closed and user taps notification
  static Future<void> _handleAppLaunch() async {
    try {
      final initialMessage = await _firebaseMessaging.getInitialMessage();
      if (initialMessage != null) {
        debugPrint('🚀 App launched from notification: ${initialMessage.notification?.title}');
        _handleMessageOpenedApp(initialMessage);
      }
    } catch (e) {
      debugPrint('❌ Error handling app launch: $e');
    }
  }

  /// Handle when user taps notification from background
  static void _handleMessageOpenedApp(RemoteMessage message) {
    debugPrint('📲 Navigating from notification tap...');
    final alertId = message.data['alertId'] ?? '';
    _handleNotificationNavigation(alertId);
  }

  /// Handle local notification tap
  static void _onLocalNotificationTapped(NotificationResponse response) {
    debugPrint('👆 Local notification tapped: ${response.payload}');
    _handleNotificationNavigation(response.payload ?? '');
  }

  // ─────────────────────────────────────────────────────────────────────────
  // SHOW NOTIFICATIONS
  // ─────────────────────────────────────────────────────────────────────────

  /// Show a local notification
  static Future<void> _showLocalNotification({
    required int id,
    required String title,
    required String body,
    required String payload,
    String priority = 'high',
  }) async {
    try {
      final androidDetails = AndroidNotificationDetails(
        'nviq_alerts',
        'NVIQ Alerts',
        channelDescription: 'Vehicle alerts and notifications',
        importance: _getPriority(priority) == Importance.max
            ? Importance.max
            : Importance.high,
        priority: _getPriority(priority) == Importance.max
            ? Priority.high
            : Priority.defaultPriority,
        playSound: true,
        enableVibration: true,
        sound: const RawResourceAndroidNotificationSound('notification'),
        // LED for high priority
        enableLights: priority == 'critical',
        ledColor: const Color.fromARGB(255, 255, 0, 0),
        ledOnMs: 1000,
        ledOffMs: 3000,
      );

      const iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        sound: 'notification.caf',
      );

      final details = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      await _localNotifications.show(
        id,
        title,
        body,
        details,
        payload: payload,
      );

      debugPrint('✅ Notification shown: $title');
    } catch (e) {
      debugPrint('❌ Error showing notification: $e');
    }
  }

  static Importance _getPriority(String priority) {
    switch (priority.toLowerCase()) {
      case 'critical':
        return Importance.max;
      case 'high':
        return Importance.high;
      case 'medium':
        return Importance.defaultImportance;
      case 'low':
        return Importance.low;
      default:
        return Importance.defaultImportance;
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // NAVIGATION HANDLING
  // ─────────────────────────────────────────────────────────────────────────

  /// Handle navigation when notification is tapped
  static void _handleNotificationNavigation(String alertId) {
    if (alertId.isEmpty) return;

    debugPrint('🔗 Navigating to alert: $alertId');

    // Call the callback if set
    onNotificationTapped?.call(alertId);

    // TODO: Implement your navigation logic
    // Example with GetX:
    // Get.toNamed('/alerts/$alertId');

    // Example with GoRouter:
    // context.go('/alerts/$alertId');

    // Example with Navigator:
    // navigatorKey.currentState?.pushNamed('/alerts', arguments: alertId);
  }

  // ─────────────────────────────────────────────────────────────────────────
  // TOPIC MANAGEMENT (FOR SEGMENTED NOTIFICATIONS)
  // ─────────────────────────────────────────────────────────────────────────

  /// Subscribe to a notification topic
  /// Example: subscribeToTopic('vehicle_123')
  static Future<void> subscribeToTopic(String topic) async {
    try {
      await _firebaseMessaging.subscribeToTopic(topic);
      debugPrint('✅ Subscribed to topic: $topic');
    } catch (e) {
      debugPrint('❌ Error subscribing to topic: $e');
    }
  }

  /// Unsubscribe from a notification topic
  static Future<void> unsubscribeFromTopic(String topic) async {
    try {
      await _firebaseMessaging.unsubscribeFromTopic(topic);
      debugPrint('✅ Unsubscribed from topic: $topic');
    } catch (e) {
      debugPrint('❌ Error unsubscribing from topic: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // BACKGROUND MESSAGE HANDLER (Called from main.dart)
  // ─────────────────────────────────────────────────────────────────────────

  /// Handle background notifications (called from main.dart background handler)
  /// This is called when the app is closed/minimized
  static Future<void> handleBackgroundMessage(RemoteMessage message) async {
    try {
      final notification = message.notification;
      if (notification == null) return;

      debugPrint('🔔 Background Message Handler Processing');
      debugPrint('Title: ${notification.title}');
      debugPrint('Body: ${notification.body}');

      // Show the notification
      await _showLocalNotification(
        id: message.hashCode,
        title: notification.title ?? 'NVIQ Alert',
        body: notification.body ?? 'New alert received',
        payload: message.data['alertId'] ?? '',
        priority: message.data['priority'] ?? 'high',
      );
    } catch (e) {
      debugPrint('❌ Error handling background message: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // GETTERS & UTILITIES
  // ─────────────────────────────────────────────────────────────────────────

  /// Get the current FCM token
  static String? get fcmToken => _fcmToken;

  /// Check if notifications are enabled
  static Future<bool> areNotificationsEnabled() async {
    final settings = await _firebaseMessaging.getNotificationSettings();
    return settings.authorizationStatus == AuthorizationStatus.authorized;
  }

  /// Request notification permissions
  static Future<AuthorizationStatus> requestNotificationPermission() async {
    final settings = await _firebaseMessaging.requestPermission();
    return settings.authorizationStatus;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // DEBUG METHODS
  // ─────────────────────────────────────────────────────────────────────────

  /// Print notification service status (for debugging)
  static Future<void> printStatus() async {
    debugPrint('═══════════════════════════════════════');
    debugPrint('📱 NOTIFICATION SERVICE STATUS');
    debugPrint('═══════════════════════════════════════');
    debugPrint('FCM Token: $_fcmToken');
    debugPrint('Notifications Enabled: ${await areNotificationsEnabled()}');
    debugPrint('Platform: ${Platform.isAndroid ? 'Android' : 'iOS'}');
    debugPrint('═══════════════════════════════════════');
  }
}