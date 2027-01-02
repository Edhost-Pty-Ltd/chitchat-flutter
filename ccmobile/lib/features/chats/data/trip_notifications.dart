import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart' show Color;

/// Android: a live trip on the lock screen, like a ride app. One ongoing
/// notification per trip with the arrival time and a progress bar, updated in
/// place (silently) as the trip moves, then "Arrived" or removed.
///
/// Viewers get it from the server's data pushes (type `trip`, onLiveTripWritten);
/// the sharer's phone draws its own from the position stream.
class TripNotifications {
  TripNotifications._();

  static const channelId = 'live_trips';
  static const _green = Color(0xFF34D186);

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static int idFor(String chatId, String messageId) => 'trip:$chatId/$messageId'.hashCode & 0x7fffffff;

  /// [data]: the push (or the sharer's own values), all strings:
  /// chatId, messageId, state (active | arrived | ended), who, destName,
  /// eta / etaFirst (ms), remainM, progress (0-100), mode (car | foot).
  static Future<void> show(FlutterLocalNotificationsPlugin local, Map<String, dynamic> data) async {
    if (!supported) return;
    final chatId = '${data['chatId'] ?? ''}';
    final messageId = '${data['messageId'] ?? ''}';
    if (chatId.isEmpty || messageId.isEmpty) return;
    final id = idFor(chatId, messageId);
    final state = '${data['state'] ?? 'active'}';
    if (state == 'ended') {
      await local.cancel(id: id);
      return;
    }
    final who = '${data['who'] ?? 'Your contact'}';
    final dest = '${data['destName'] ?? 'their destination'}';
    final eta = int.tryParse('${data['eta'] ?? ''}');
    final first = int.tryParse('${data['etaFirst'] ?? ''}');
    final remain = double.tryParse('${data['remainM'] ?? ''}');
    final progress = (int.tryParse('${data['progress'] ?? ''}') ?? 0).clamp(0, 100);
    final walking = data['mode'] == 'foot';
    final hm = DateFormat.Hm();

    final String title;
    final String body;
    if (state == 'arrived') {
      title = '$who arrived';
      body = 'At $dest';
    } else {
      final etaAt = eta == null ? null : DateTime.fromMillisecondsSinceEpoch(eta);
      final minsLeft = etaAt == null ? null : (etaAt.difference(DateTime.now()).inSeconds / 60).round();
      final late = (eta != null && first != null) ? ((eta - first) / 60000).round() : 0;
      title = etaAt == null
          ? '$who is on the way'
          : 'Arriving ${hm.format(etaAt)}${minsLeft != null && minsLeft > 0 ? ' · $minsLeft min' : ''}';
      body = [
        '${walking ? '🚶' : '🚗'} $who → $dest',
        if (remain != null) remain < 1000 ? '${(remain / 10).round() * 10} m left' : '${(remain / 1000).toStringAsFixed(1)} km left',
        if (late >= 2) '$late min late',
      ].join(' · ');
    }

    await local.show(
      id: id,
      title: title,
      body: body,
      payload: jsonEncode({'type': 'trip', 'chatId': chatId, 'messageId': messageId}),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          'Live trips',
          channelDescription: 'Where people sharing a trip with you are, and when they arrive',
          importance: Importance.defaultImportance,
          priority: Priority.high,
          category: AndroidNotificationCategory.navigation,
          visibility: NotificationVisibility.public,
          icon: 'ic_notification',
          color: _green,
          ongoing: state == 'active',
          autoCancel: state != 'active',
          onlyAlertOnce: true,
          showWhen: false,
          showProgress: state == 'active',
          maxProgress: 100,
          progress: progress,
          subText: state == 'active' ? 'Live trip' : 'Trip ended',
          styleInformation: BigTextStyleInformation(body),
          timeoutAfter: state == 'arrived' ? 30 * 60 * 1000 : null,
        ),
      ),
    );
  }
}
