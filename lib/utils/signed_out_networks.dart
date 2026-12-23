import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/quiet_hours.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:matrix/matrix.dart';

/// Payload of the notification below: a tap opens Settings → Networks.
const networksPayload = 'networks';

const _signedOut = {'BAD_CREDENTIALS', 'LOGGED_OUT'};
const _working = {'CONNECTED', 'BACKFILLING'};

/// Which networks in [states] (see bridgeProblems) to notify about, and which
/// are [fixed], given the ones already [notified]. A bridge that is restarting
/// is neither, so it doesn't notify twice.
({Set<String> fresh, Set<String> fixed}) signedOutChanges(
  Map<String, Object?> states,
  Set<String> notified,
) {
  String? state(String bridge) => (states[bridge] as Map?)?['state'] as String?;
  return (
    fresh: {
      for (final b in states.keys)
        if (_signedOut.contains(state(b)) && !notified.contains(b)) b,
    },
    fixed: {
      for (final b in notified)
        if (!states.containsKey(b) || _working.contains(state(b))) b,
    },
  );
}

/// LJ fork: a notification, once per sign-out, when a network needs you to sign
/// in again. Runs on every sync.
// shortcut: needs the app running (background sync counts); a push from the
// server would be needed to reach a phone where it's fully closed.
Future<void> notifySignedOutNetworks(Client client) async {
  final states = client.accountData['tech.mylegacy.bridge_states']?.content;
  if (states == null || !AppSettings.deviceNotifications.value) return;
  final key = 'io.github.ljlongwing.signed_out_networks|${client.clientName}';
  final notified = {...?AppSettings.store.getStringList(key)};
  var (:fresh, :fixed) = signedOutChanges(states, notified);
  // Not recorded, so it notifies when quiet hours end.
  if (inQuietHours(
    DateTime.now(),
    AppSettings.quietHoursFrom.value,
    AppSettings.quietHoursTo.value,
  )) {
    fresh = {};
  }
  if (fresh.isEmpty && fixed.isEmpty) return;
  final saved = AppSettings.store.setStringList(
    key,
    notified.difference(fixed).union(fresh).toList(),
  );
  final plugin = FlutterLocalNotificationsPlugin();
  int id(String bridge) => '$key|$bridge'.hashCode;
  try {
    for (final bridge in fixed) {
      await plugin.cancel(id: id(bridge));
    }
    for (final bridge in fresh) {
      final network = (states[bridge] as Map)['network'] ?? bridge;
      await plugin.show(
        id: id(bridge),
        title: '$network signed you out',
        body: "New messages won't arrive until you reconnect it.",
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            AppConfig.pushNotificationsChannelId,
            'Incoming messages',
            actions: [
              AndroidNotificationAction(
                'reconnect',
                'Reconnect',
                showsUserInterface: true,
              ),
            ],
          ),
          windows: WindowsNotificationDetails(),
        ),
        payload: networksPayload,
      );
    }
  } catch (e, s) {
    Logs().w('Signed-out network notification failed', e, s);
  }
  await saved;
}
