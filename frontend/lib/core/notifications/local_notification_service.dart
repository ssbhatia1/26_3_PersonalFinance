import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

abstract interface class LocalNotificationDriver {
  Future<bool> requestPermission();
  Future<void> scheduleDailyReminder({required int hour, required int minute});
  Future<void> cancelDailyReminder();
}

/// Offline OS notification adapter. It intentionally contains no backend or
/// network dependency; financial operations remain independent of delivery.
class LocalNotificationService {
  LocalNotificationService._(this._driver);

  static final LocalNotificationService instance = LocalNotificationService._(
    _PluginLocalNotificationDriver(),
  );

  @visibleForTesting
  factory LocalNotificationService.forTesting(LocalNotificationDriver driver) =>
      LocalNotificationService._(driver);

  final LocalNotificationDriver _driver;

  /// Returns false when the user or operating system denies notification access.
  Future<bool> scheduleDailyReminder({
    required int hour,
    required int minute,
  }) async {
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      throw ArgumentError('Reminder time is invalid.');
    }
    if (!await _driver.requestPermission()) return false;
    await _driver.scheduleDailyReminder(hour: hour, minute: minute);
    return true;
  }

  Future<void> cancelDailyReminder() => _driver.cancelDailyReminder();
}

class _PluginLocalNotificationDriver implements LocalNotificationDriver {
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> _initialize() async {
    if (_initialized) return;
    tz.initializeTimeZones();
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      ),
      macOS: DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      ),
      windows: WindowsInitializationSettings(
        appName: 'Personal Finance',
        appUserModelId: 'com.personalfinance.app',
        guid: 'f31a2e71-42a7-4f1d-a2a1-7de68c5e01d1',
      ),
    );
    final initialized = await _plugin.initialize(settings);
    if (initialized == false) {
      throw StateError('The notification service could not initialize.');
    }
    _initialized = true;
  }

  @override
  Future<bool> requestPermission() async {
    await _initialize();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      return await android.requestNotificationsPermission() ?? false;
    }
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    if (ios != null) {
      return await ios.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          ) ??
          false;
    }
    final macos = _plugin
        .resolvePlatformSpecificImplementation<
          MacOSFlutterLocalNotificationsPlugin
        >();
    if (macos != null) {
      return await macos.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          ) ??
          false;
    }
    // Windows and Linux do not expose a notification permission prompt through
    // this plugin; successful initialization is sufficient there.
    return true;
  }

  @override
  Future<void> scheduleDailyReminder({
    required int hour,
    required int minute,
  }) async {
    final now = tz.TZDateTime.now(tz.local);
    var scheduled = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );
    if (!scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    await _plugin.zonedSchedule(
      1001,
      'Personal finance reminder',
      'Review today’s finances',
      scheduled,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'daily_reminders',
          'Daily reminders',
          channelDescription: 'Local personal finance reminders',
          importance: Importance.defaultImportance,
        ),
        iOS: DarwinNotificationDetails(),
        macOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  @override
  Future<void> cancelDailyReminder() async {
    await _initialize();
    await _plugin.cancel(1001);
  }
}
