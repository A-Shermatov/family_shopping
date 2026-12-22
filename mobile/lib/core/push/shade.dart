import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Tags the server puts on a circle's «добавил(а)» and «Срочно» pushes.
List<String> _tagPrefixes(int circleId) => ['items_added:$circleId:', 'item_urgent:$circleId:'];

/// Takes a circle's new-item notifications out of the notification shade of this phone.
///
/// Called when the shared list has been looked at here, and when the server's silent
/// «dismiss» push says it was looked at on another phone of the same account.
/// Works in the background isolate of push messages too. Android only: iOS keeps them
/// until they are opened or swiped away.
Future<void> clearCircleNotifications(int circleId) async {
  if (kIsWeb || !Platform.isAndroid) return;
  try {
    final plugin = FlutterLocalNotificationsPlugin();
    final prefixes = _tagPrefixes(circleId);
    for (final n in await plugin.getActiveNotifications()) {
      final tag = n.tag;
      if (tag != null && prefixes.any(tag.startsWith)) await plugin.cancel(n.id ?? 0, tag: tag);
    }
  } catch (e) {
    debugPrint('Could not clear notifications of circle $circleId: $e');
  }
}
