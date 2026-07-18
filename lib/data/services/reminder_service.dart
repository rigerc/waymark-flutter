import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class ReminderService {
  ReminderService({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();
  final FlutterLocalNotificationsPlugin _plugin;
  static const id = 82491;

  Future<void> initialize() async {
    tz_data.initializeTimeZones();
    final timezone = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(timezone.identifier));
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
  }

  Future<bool> requestPermission() async {
    final android = await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
    final ios = await _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.requestPermissions(alert: true, sound: true, badge: true);
    return android ?? ios ?? true;
  }

  Future<void> cancel() => _plugin.cancel(id: id);

  Future<void> schedule({
    required int hour,
    required int minute,
    required String title,
    required String body,
  }) async {
    await cancel();
    final schedule = dailyReminderSchedule(hour: hour, minute: minute);
    await scheduleNotification(
      date: schedule.date,
      components: schedule.components,
      title: title.trim().isEmpty ? "How's your day going?" : title.trim(),
      body: body.trim().isEmpty
          ? 'Take a moment to log your mood in Waymark.'
          : body.trim(),
    );
  }

  @protected
  Future<void> scheduleNotification({
    required tz.TZDateTime date,
    required DateTimeComponents components,
    required String title,
    required String body,
  }) => _plugin.zonedSchedule(
    id: id,
    title: title,
    body: body,
    scheduledDate: date,
    notificationDetails: const NotificationDetails(
      android: AndroidNotificationDetails(
        'waymark-reminders',
        'Mood reminders',
        channelDescription: 'Your optional daily Waymark reminder',
        importance: Importance.defaultImportance,
      ),
      iOS: DarwinNotificationDetails(),
    ),
    androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    matchDateTimeComponents: components,
  );
}

({tz.TZDateTime date, DateTimeComponents components}) dailyReminderSchedule({
  required int hour,
  required int minute,
  tz.TZDateTime? now,
}) {
  final current = now ?? tz.TZDateTime.now(tz.local);
  var next = tz.TZDateTime(
    current.location,
    current.year,
    current.month,
    current.day,
    hour,
    minute,
  );
  if (!next.isAfter(current)) {
    next = tz.TZDateTime(
      current.location,
      current.year,
      current.month,
      current.day + 1,
      hour,
      minute,
    );
  }
  return (date: next, components: DateTimeComponents.time);
}
