import 'package:fluffychat/config/setting_keys.dart';
import 'package:flutter/widgets.dart';
import 'package:matrix/matrix.dart';

bool _running = false;
bool _again = false;

/// LJ fork: brings the chat list up to date while LegacyChat is off screen, so
/// it's already current when opened.
///
/// Android cuts a background app's network after about 5 seconds and freezes it
/// after 30, so the normal sync loop is dead by then. A push gives us both back
/// for a moment: call this on every push.
Future<void> catchUpInBackground(List<Client> clients) async {
  if (!AppSettings.syncInBackground.value || _onScreen) return;
  // Pushes come in bursts: one more round afterwards covers them all.
  _again = true;
  if (_running) return;
  _running = true;
  final watch = Stopwatch()..start();
  try {
    while (_again && !_onScreen) {
      _again = false;
      await Future.wait([
        for (final client in clients)
          if (client.isLogged()) _syncNow(client),
      ]);
    }
    Logs().i('Background catch-up took ${watch.elapsedMilliseconds} ms');
  } catch (e, s) {
    Logs().w('Background catch-up failed', e, s);
  } finally {
    _running = false;
  }
}

AppLifecycleState? get _state => WidgetsBinding.instance.lifecycleState;

bool get _onScreen =>
    _state == null ||
    _state == AppLifecycleState.resumed ||
    _state == AppLifecycleState.inactive;

Future<void> _syncNow(Client client) async {
  // The request that was waiting when the network went away never answers.
  await client.abortSync();
  await client.oneShotSync(timeout: Duration.zero);
  // Detached = started by a push, with no screen yet: no loop (see main.dart).
  client.backgroundSync = _state != AppLifecycleState.detached;
}
