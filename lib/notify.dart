import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'src/rust/api/types.dart';

/// Notifications while the app is out of sight. They are made on the phone: there is no server in between, so they come
/// for as long as the system lets the app run on.
class Notifier {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// [onTap] gets the thread's id, also when the tap started the app.
  Future<void> start(void Function(String thread) onTap) async {
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_notification'),
          // Asked for once there is a desktop to hear from.
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: (r) {
          if (r.payload case final id?) onTap(id);
        },
      );
      _ready = true;
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch != null && launch.didNotificationLaunchApp) {
        if (launch.notificationResponse?.payload case final id?) onTap(id);
      }
    } catch (e) {
      debugPrint('No notifications: $e');
    }
  }

  Future<void> askPermission() async {
    if (!_ready) return;
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
    await _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.requestPermissions(alert: true, sound: true);
  }

  String? _watching;

  /// Android: a quiet, lasting notification, which keeps the app listening while it is away. [text] null: enough.
  Future<void> watch(String title, String? text) async {
    if (!_ready || defaultTargetPlatform != TargetPlatform.android) return;
    final now = text == null ? null : '$title\n$text';
    if (now == _watching) return;
    _watching = now;
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    try {
      if (text == null) {
        await android?.stopForegroundService();
      } else {
        await android?.startForegroundService(
          id: 0x7fffffff,
          title: title,
          body: text,
          startType: AndroidServiceStartType.startNotSticky,
          foregroundServiceTypes: {
            AndroidServiceForegroundType.foregroundServiceTypeConnectedDevice,
          },
          notificationDetails: const AndroidNotificationDetails(
            'watching',
            'Watching',
            channelDescription: 'Shown while agents work, to hear from them',
            importance: Importance.low,
            priority: Priority.low,
            ongoing: true,
            onlyAlertOnce: true,
            showWhen: false,
            category: AndroidNotificationCategory.service,
          ),
        );
      }
    } catch (e) {
      debugPrint('Can’t keep watching: $e');
      _watching = null;
    }
  }

  Future<void> show(Attention a) async {
    if (!_ready) return;
    final asks = a.kind == AttentionKind.asks;
    await _plugin.show(
      id: a.thread.hashCode & 0x7fffffff, // a thread has one, its latest
      title: a.title,
      body: a.text,
      payload: a.thread,
      notificationDetails: NotificationDetails(
        android: asks
            ? const AndroidNotificationDetails(
                'asks',
                'Questions',
                channelDescription: 'An agent waits for your answer',
                importance: Importance.high,
                priority: Priority.high,
              )
            : const AndroidNotificationDetails(
                'done',
                'Finished work',
                channelDescription: 'An agent has finished',
              ),
        iOS: DarwinNotificationDetails(
          threadIdentifier: a.thread,
          interruptionLevel: asks
              ? InterruptionLevel.timeSensitive
              : InterruptionLevel.active,
        ),
      ),
    );
  }
}
