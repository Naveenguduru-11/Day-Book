import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class ReminderService {
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool available = false;
  bool _initialized = false;
  String? warning;
  void Function(String?)? onTask;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    tzdata.initializeTimeZones();
    if (kIsWeb || ![TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.macOS]
        .contains(defaultTargetPlatform)) {
      warning = 'Reminders appear in the notification center. Background scheduling is available on Android, iOS and macOS.';
      return;
    }
    try {
      await _plugin.initialize(const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(requestAlertPermission: false,
          requestBadgePermission: false, requestSoundPermission: false),
        macOS: DarwinInitializationSettings(requestAlertPermission: false,
          requestBadgePermission: false, requestSoundPermission: false)),
        onDidReceiveNotificationResponse: (r) => onTask?.call(r.payload));
      available = true;
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true) {
        onTask?.call(launch!.notificationResponse?.payload);
      }
    } catch (_) { warning = 'Device reminders are unavailable. Use the in-app notification center.'; }
  }

  Future<bool> requestPermission() async {
    await initialize();
    if (!available) return false;
    bool allowed = true;
    if (defaultTargetPlatform == TargetPlatform.android) {
      allowed = await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission() ?? false;
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      allowed = await _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, badge: true, sound: true) ?? false;
    } else if (defaultTargetPlatform == TargetPlatform.macOS) {
      allowed = await _plugin.resolvePlatformSpecificImplementation<MacOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, badge: true, sound: true) ?? false;
    }
    warning = allowed ? null : 'Device notifications are disabled. Enable them in system settings; in-app reminders remain available.';
    return allowed;
  }

  Future<void> schedule(Map<String, dynamic> preferences,
      List<Map<String, dynamic>> tasks) async {
    await initialize();
    if (!available) return;
    try {
      await _plugin.cancelAll();
      if (preferences['notificationsEnabled'] == false) return;
      final location = tz.getLocation(preferences['timezone'] as String? ?? 'Asia/Kolkata');
      final now = tz.TZDateTime.now(location);
      final time = (preferences['reminderTime'] as String? ?? '20:00').split(':');
      var next = tz.TZDateTime(location, now.year, now.month, now.day,
        int.parse(time[0]), int.parse(time[1]));
      if (!next.isAfter(now)) next = tz.TZDateTime(location, now.year, now.month,
        now.day + 1, int.parse(time[0]), int.parse(time[1]));
      const details = NotificationDetails(
        android: AndroidNotificationDetails('daybook_reminders', 'Daily reminders',
          channelDescription: 'Task reminders and the daily expense review',
          importance: Importance.defaultImportance, priority: Priority.defaultPriority),
        iOS: DarwinNotificationDetails(), macOS: DarwinNotificationDetails());
      await _plugin.zonedSchedule(1, 'A quick daily check-in',
        'Have you recorded all your expenses today?', next, details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time, payload: 'daily_review');
      final sorted = [...tasks]..sort((a,b) => '${a['scheduledDate']} ${a['reminderTime']}'
        .compareTo('${b['scheduledDate']} ${b['reminderTime']}'));
      var id = 2;
      for (final task in sorted) {
        if (id > 50) break; // iOS permits a limited number of pending notifications.
        if (task['taskStatus'] == 'completed' || task['reminderTime'] == null ||
          task['reminderTime'] == '') continue;
        final date = DateTime.tryParse(task['scheduledDate'] as String? ?? '');
        final reminder = task['reminderTime'].toString().split(':');
        if (date == null || reminder.length < 2) continue;
        final at = tz.TZDateTime(location, date.year, date.month, date.day,
          int.parse(reminder[0]), int.parse(reminder[1]));
        if (!at.isAfter(now)) continue;
        await _plugin.zonedSchedule(id++, task['title'] as String,
          'Your planned activity is coming up.', at, details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: task['id'] as String);
      }
    } catch (_) {
      warning = 'Some device reminders could not be scheduled. Check notification permissions and your time zone.';
    }
  }
  Future<void> cancel() async { if (available) await _plugin.cancelAll(); }
}
