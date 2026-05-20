// lib/services/permissions_service.dart

import 'dart:typed_data';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'dart:io' show Platform;

class PermissionsService {
  static final PermissionsService _instance = PermissionsService._internal();

  factory PermissionsService() {
    return _instance;
  }

  PermissionsService._internal();

  final FlutterLocalNotificationsPlugin _flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();

  Future<void> initializePermissions() async {
    await _initializeLocalNotifications();

    if (Platform.isAndroid) {
      await _requestAndroidPermissions();
    } else if (Platform.isIOS) {
      await _requestIOSPermissions();
    }
  }

  Future<void> _requestAndroidPermissions() async {
    // Detect Android SDK version to request correct storage permissions
    final androidInfo = await DeviceInfoPlugin().androidInfo;
    final sdkInt = androidInfo.version.sdkInt;

    final permissions = <Permission>[
      Permission.location,
      Permission.locationWhenInUse,
      Permission.notification,
      Permission.camera,
      // Android 13+ (API 33+): use granular media permissions
      // Android 12 and below: use legacy storage permission
      if (sdkInt >= 33) ...[
        Permission.photos, // READ_MEDIA_IMAGES
        Permission.videos, // READ_MEDIA_VIDEO
      ] else
        Permission.storage, // READ_EXTERNAL_STORAGE (legacy)
    ];

    for (final permission in permissions) {
      final status = await permission.request();
      if (status.isDenied) {
        debugPrint('❌ Permission denied: ${permission.toString()}');
      } else if (status.isPermanentlyDenied) {
        debugPrint('⚠️ Permission permanently denied: ${permission.toString()}');
      } else if (status.isGranted) {
        debugPrint('✅ Permission granted: ${permission.toString()}');
      }
    }
  }

  Future<void> _requestIOSPermissions() async {
    final permissions = <Permission>[
      Permission.location,
      Permission.notification,
      Permission.camera,
      Permission.photos,
    ];

    for (final permission in permissions) {
      final status = await permission.request();
      if (status.isDenied) {
        debugPrint('❌ Permission denied: ${permission.toString()}');
      } else if (status.isPermanentlyDenied) {
        debugPrint('⚠️ Permission permanently denied: ${permission.toString()}');
      } else if (status.isGranted) {
        debugPrint('✅ Permission granted: ${permission.toString()}');
      }
    }
  }

  static Future<void> showPermissionDeniedDialog(
    BuildContext context, {
    required String title,
    required String message,
    required Permission permission,
  }) async {
    return showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              openAppSettings();
              Navigator.of(context).pop();
            },
            child: const Text('Open Settings'),
          ),
        ],
      ),
    );
  }

  Future<bool> isPermissionGranted(Permission permission) async {
    final status = await permission.status;
    return status.isGranted;
  }

  Future<bool> hasLocationPermission() async {
    return isPermissionGranted(Permission.location);
  }

  Future<bool> hasNotificationPermission() async {
    return isPermissionGranted(Permission.notification);
  }

  Future<bool> hasCameraPermission() async {
    return isPermissionGranted(Permission.camera);
  }

  /// Returns true if the app has storage/media read access,
  /// checking the correct permission based on Android version.
  Future<bool> hasStoragePermission() async {
    if (!Platform.isAndroid) {
      return isPermissionGranted(Permission.photos);
    }
    final androidInfo = await DeviceInfoPlugin().androidInfo;
    if (androidInfo.version.sdkInt >= 33) {
      return isPermissionGranted(Permission.photos);
    }
    return isPermissionGranted(Permission.storage);
  }

  Future<bool> requestLocationPermission() async {
    final status = await Permission.location.request();
    debugPrint('Location permission: ${status.toString()}');
    return status.isGranted;
  }

  Future<bool> requestNotificationPermission() async {
    final status = await Permission.notification.request();
    debugPrint('Notification permission: ${status.toString()}');
    return status.isGranted;
  }

  Future<bool> requestCameraPermission() async {
    final status = await Permission.camera.request();
    debugPrint('Camera permission: ${status.toString()}');
    return status.isGranted;
  }

  /// Requests the correct storage/media permission based on Android version.
  Future<bool> requestStoragePermission() async {
    if (!Platform.isAndroid) {
      final status = await Permission.photos.request();
      return status.isGranted;
    }
    final androidInfo = await DeviceInfoPlugin().androidInfo;
    if (androidInfo.version.sdkInt >= 33) {
      // Android 13+: request both image and video access
      final results = await [
        Permission.photos,
        Permission.videos,
      ].request();
      return results[Permission.photos]?.isGranted ?? false;
    } else {
      final status = await Permission.storage.request();
      return status.isGranted;
    }
  }

  Future<void> _initializeLocalNotifications() async {
    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const DarwinInitializationSettings iosSettings =
        DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    const InitializationSettings initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _flutterLocalNotificationsPlugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        debugPrint('📲 Notification tapped: ${response.payload}');
      },
    );

    if (Platform.isAndroid) {
      final AndroidFlutterLocalNotificationsPlugin? androidImplementation =
          _flutterLocalNotificationsPlugin
              .resolvePlatformSpecificImplementation<
                  AndroidFlutterLocalNotificationsPlugin>();
      if (androidImplementation != null) {
        await androidImplementation.requestNotificationsPermission();
      }
    }

    if (Platform.isIOS) {
      final IOSFlutterLocalNotificationsPlugin? iosImplementation =
          _flutterLocalNotificationsPlugin
              .resolvePlatformSpecificImplementation<
                  IOSFlutterLocalNotificationsPlugin>();
      if (iosImplementation != null) {
        await iosImplementation.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
      }
    }
  }

  Future<void> showAlertNotification({
    required String title,
    required String body,
    required String vehicleName,
    required String alertPriority,
    String? payload,
  }) async {
    final AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
      'alerts_channel',
      'Fleet Alerts',
      channelDescription: 'Real-time alerts for vehicle tracking',
      importance: _importanceFromPriority(alertPriority),
      priority: Priority.high,
      color: _colorFromPriority(alertPriority),
      sound: const RawResourceAndroidNotificationSound('alert_sound'),
      vibrationPattern: Int64List.fromList([0, 250, 250, 250]),
      enableVibration: true,
      playSound: true,
      showProgress: false,
      styleInformation: BigTextStyleInformation(body),
    );

    const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      sound: 'alert_sound.aiff',
    );

    final NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _flutterLocalNotificationsPlugin.show(
      vehicleName.hashCode,
      title,
      body,
      notificationDetails,
      payload: payload ?? vehicleName,
    );

    debugPrint('📱 Alert notification shown: $title');
  }

  Future<void> showGeofenceNotification({
    required String vehicleName,
    required String geofenceName,
    required String event,
  }) async {
    final isEntry = event == 'ENTERED';
    final title = isEntry
        ? '🚗 $vehicleName entered $geofenceName'
        : '🚗 $vehicleName exited $geofenceName';
    final body = isEntry
        ? 'Vehicle crossed geofence boundary.'
        : 'Vehicle left geofence zone.';

    final AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
      'geofence_channel',
      'Geofence Alerts',
      channelDescription: 'Notifications for geofence entry/exit events',
      importance: Importance.high,
      priority: Priority.high,
      sound: const RawResourceAndroidNotificationSound('geofence_alert'),
      vibrationPattern: Int64List.fromList([0, 200, 100, 200]),
      enableVibration: true,
      playSound: true,
    );

    const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    final NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _flutterLocalNotificationsPlugin.show(
      '${vehicleName}_geofence'.hashCode,
      title,
      body,
      notificationDetails,
      payload: 'geofence_${vehicleName}_$event',
    );

    debugPrint('🗺️ Geofence notification: $title');
  }

  Future<void> showTripNotification({
    required String vehicleName,
    required String tripStatus,
    required String distance,
    required String duration,
  }) async {
    final emoji = tripStatus == 'started'
        ? '🚀'
        : tripStatus == 'ended'
            ? '🏁'
            : '⏸️';
    final title = '$emoji Trip $tripStatus: $vehicleName';
    final body = 'Distance: $distance | Duration: $duration';

    final AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
      'trip_channel',
      'Trip Events',
      channelDescription: 'Notifications for trip start/end events',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      sound: const RawResourceAndroidNotificationSound('trip_alert'),
    );

    const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    final NotificationDetails notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _flutterLocalNotificationsPlugin.show(
      '${vehicleName}_trip'.hashCode,
      title,
      body,
      notificationDetails,
      payload: 'trip_${vehicleName}_$tripStatus',
    );

    debugPrint('🛣️ Trip notification: $title');
  }

  Future<void> cancelNotification(String vehicleName) async {
    await _flutterLocalNotificationsPlugin.cancel(vehicleName.hashCode);
    debugPrint('🚫 Notification cancelled for $vehicleName');
  }

  Future<void> cancelAllNotifications() async {
    await _flutterLocalNotificationsPlugin.cancelAll();
    debugPrint('🚫 All notifications cancelled');
  }

  Importance _importanceFromPriority(String priority) {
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

  Color _colorFromPriority(String priority) {
    switch (priority.toLowerCase()) {
      case 'critical':
        return const Color(0xffef4444);
      case 'high':
        return const Color(0xfff97316);
      case 'medium':
        return const Color(0xfffbbf24);
      case 'low':
        return const Color(0xff10b981);
      default:
        return const Color(0xff3b82f6);
    }
  }
}