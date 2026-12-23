// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/pages/connect_networks/bridge_api.dart';
import 'package:fluffychat/pages/connect_networks/cookie_login_page.dart';
import 'package:fluffychat/pages/connect_networks/remote_signin_page.dart';
import 'package:fluffychat/utils/local_sms.dart';
import 'package:fluffychat/utils/phone_sms_bridge.dart';
import 'package:fluffychat/utils/transcribe.dart' show signinAvailable;
import 'package:fluffychat/utils/verification_code.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_modal_action_popup.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' show Event;
import 'package:pretty_qr_code/pretty_qr_code.dart';

/// LJ fork: "Networks": the homeserver's bridges (via the server add-on),
/// what each user has connected, and connect/reconnect/disconnect, all
/// driven by the bridges' own login steps instead of chatting with a bot.
/// "(719) 555-0100" → "+17195550100". Telegram rejects anything but +digits.
// shortcut: a bare 10-digit number is assumed to be US/Canada (+1); all our
// users are in the US.
String normalizePhone(String input) {
  final digits = input.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return input;
  if (input.trim().startsWith('+')) return '+$digits';
  if (digits.length == 10) return '+1$digits';
  if (digits.length == 11 && digits.startsWith('1')) return '+$digits';
  return '+$digits';
}

class ConnectNetworks extends StatefulWidget {
  const ConnectNetworks({super.key});

  @override
  State<ConnectNetworks> createState() => _ConnectNetworksState();
}

class _Bridge {
  final BridgeApi api;
  final Map<String, dynamic> whoami;
  _Bridge(this.api, this.whoami);

  String get displayName =>
      whoami['network']?['displayname'] as String? ?? api.name;
  Uri? get icon =>
      Uri.tryParse(whoami['network']?['network_icon'] as String? ?? '');
  List get logins => whoami['logins'] as List? ?? const [];
  // Bridges' DEBUG_* flows are for developers, not people signing in.
  List get flows => (whoami['login_flows'] as List? ?? const [])
      .where((f) => !'${f['id']}'.startsWith('DEBUG'))
      .toList();
}

/// Sign-in choices per bridge, in the order offered: label, and whether it
/// needs the built-in browser (Android/Windows app). A null label hides a
/// developer option (bot tokens, raw cookies, duplicates).
// Where to find the network's own settings we send people to: these are
// hard to find in Meta's apps. Shown from the ? on the network's card.
const Map<String, String> _networkHelp = {
  'meta':
      'If Facebook stops working with "Checkpoint required" or '
      '"bad credentials":\n'
      '1. Open the Facebook app or facebook.com and sign in. Facebook asks '
      '"Was this you?" about a new login (it may say Linux or Denver). '
      'Confirm it was you.\n'
      '2. Back here, tap your Facebook account below and choose Reconnect.\n'
      'Facebook may ask again in the first few days; do the same thing.\n\n'
      'Encrypted chats PIN (to see older encrypted chat history):\n'
      'It is NOT in the Facebook app\'s "Settings & privacy". Open Messenger '
      '(the Messenger app, or the chat bubble in the Facebook app) → tap ☰ or '
      'your picture → the gear (Settings) → Privacy & safety → End-to-end '
      'encrypted chats → Message storage.\n'
      'If you know your PIN, use Change PIN. Do NOT use Forgot PIN / Reset '
      'PIN unless you have to: Facebook then deletes your old encrypted chat '
      'history for good, and only new messages show up here.\n'
      'On a computer: facebook.com/messages → your picture or ⋯ → '
      'Privacy & safety → End-to-end encrypted chats → Message storage.\n'
      'Tip: type "message storage" in the settings search box.\n\n'
      'Chats with no history to show stay hidden until a new message arrives.',
  'instagram':
      'If Instagram stops working with "Checkpoint required" or '
      '"bad credentials":\n'
      '1. Open the Instagram app and sign in. Instagram asks "Was this you?" '
      'about a new login. Confirm it was you.\n'
      '2. Back here, tap your Instagram account below and choose Reconnect.',
};

const Map<String, Map<String, (String?, bool)>> _flowLabels = {
  'gmessages': {'google': ('Google account (pair with your phone)', false)},
  'gvoice': {'cookies': ('Sign in with Google', true)},
  'linkedin': {
    'cookies': ('Sign in on linkedin.com (also with Google or Apple)', true),
    'password': ('LinkedIn password (not if you use Google or Apple)', false),
  },
  'mattermost': {
    'mm-login-password': ('Email and password', false),
    'mm-login-webview': ('Sign in on the Mattermost site (SSO)', true),
    'mm-login-pat': (null, false),
    'mm-login-cookie': (null, false),
  },
  'meta': {
    'messenger-lite-android': ('Email or phone and password', false),
    'facebook': ('Sign in on facebook.com', true),
    'messenger': (null, false),
    'messenger-lite': (null, false),
  },
  'slack': {
    'email': ('Email (Slack sends you a code)', false),
    'token': (null, false),
    'app': (null, false),
  },
  'telegram': {
    'phone': ('Phone number (Telegram sends you a code)', false),
    'qr': ('QR code (scan with Telegram on another device)', false),
    'bot': (null, false),
    'manual': (null, false),
  },
  'whatsapp': {
    'phone': ('Pairing code (enter your phone number)', false),
    'qr': ('QR code (scan with WhatsApp on another device)', false),
  },
  'signal': {'qr': ('QR code (scan with Signal on your phone)', false)},
  'discord': {
    'machine': ('Email or phone and password', false),
    'qr': ('QR code (scan with the Discord app)', false),
    'token': ('Sign in on discord.com', true),
  },
  'twitter': {
    'password': ('Username and password', false),
    'cookies': ('Sign in on x.com', true),
    'google': ('Sign in with Google', true),
    'apple': ('Sign in with Apple', true),
  },
  'bluesky': {'password': ('Username and password', false)},
  'phonesms': {'phone': ('This phone', false)},
  'instagram': {
    'android': ('Username and password', false),
    'instagram': ('Sign in on instagram.com', true),
    'instagram-password': (null, false),
  },
};

/// The bridge's network icon (mxc, usually on maunium.net: the homeserver
/// must federate with it), or the name's first letter.
class _NetworkIcon extends StatelessWidget {
  final _Bridge bridge;
  const _NetworkIcon(this.bridge);

  @override
  Widget build(BuildContext context) {
    final letter = CircleAvatar(
      child: Text(bridge.displayName.characters.first),
    );
    final icon = bridge.icon;
    if (icon == null || !icon.hasScheme) return letter;
    return ClipOval(
      child: MxcImage(
        uri: icon,
        width: 40,
        height: 40,
        fit: BoxFit.cover,
        client: bridge.api.client,
        placeholder: (_) => letter,
      ),
    );
  }
}

const _stateLabels = {
  'CONNECTED': 'Connected',
  'BACKFILLING': 'Connected',
  'CONNECTING': 'Connecting…',
  'STARTING': 'Connecting…',
  'BAD_CREDENTIALS': 'Signed out: tap to reconnect',
  'LOGGED_OUT': 'Signed out: tap to reconnect',
  'TRANSIENT_DISCONNECT': 'Connection problem',
  'UNKNOWN_ERROR': 'Connection problem',
};

class _ConnectNetworksState extends State<ConnectNetworks> {
  late Future<List<_Bridge>> _bridges = _load();

  Future<List<_Bridge>> _load() async {
    final client = Matrix.of(context).client;
    final names = await BridgeApi.list(client);
    final all = await Future.wait(
      names.map((n) async {
        final api = BridgeApi(client, n);
        try {
          return _Bridge(api, await api.get('whoami'));
        } catch (_) {
          return null; // bridge down: leave it out rather than fail the page
        }
      }),
    );
    return all.nonNulls.toList()
      ..sort((a, b) => a.displayName.compareTo(b.displayName));
  }

  void _reload() => setState(() => _bridges = _load());

  Future<void> _connect(_Bridge b, {String? loginId}) async {
    // LJ fork: this phone *is* the texts network: no sign-in, just permissions.
    if (b.api.name == PhoneSmsBridge.bridgeName) {
      if (!PhoneSmsBridge.supported) {
        await showOkAlertDialog(
          context: context,
          title: 'Connect ${b.displayName}',
          message:
              'Open LegacyChat on the Android phone that has your texts and '
              'connect this there (Settings → Networks). Your texts then show '
              'up here too.',
        );
        return;
      }
      // Google Messages users keep RCS with the Google Messages network.
      if (loginId == null &&
          await LocalSms.defaultSmsPackage() ==
              'com.google.android.apps.messaging') {
        final gm = (await _bridges)
            .where((x) => x.api.name == 'gmessages')
            .firstOrNull;
        if (gm != null && mounted) {
          final choice = await showModalActionPopup<String>(
            context: context,
            title: 'This phone uses Google Messages',
            message:
                'Connecting ${gm.displayName} instead keeps RCS: typing dots, '
                'read receipts, full-size photos and RCS group chats. '
                '${b.displayName} only sees regular texts and picture messages.',
            cancelLabel: 'Cancel',
            actions: [
              AdaptiveModalAction(
                label: 'Use ${gm.displayName}',
                value: 'gm',
                isDefaultAction: true,
              ),
              AdaptiveModalAction(label: 'Continue anyway', value: 'texts'),
            ],
          );
          if (choice == 'gm') return _connect(gm);
          if (choice != 'texts' || !mounted) return;
        }
      }
      if (!mounted) return;
      final client = Matrix.of(context).client;
      final result = await showFutureLoadingDialog(
        context: context,
        future: () async {
          if (!await PhoneSmsBridge.connect(client)) {
            throw Exception(
              'LegacyChat needs permission to read and send texts',
            );
          }
          // The service registers within a few seconds.
          for (var i = 0; i < 20; i++) {
            await Future.delayed(const Duration(seconds: 1));
            final who = await b.api.get('whoami');
            if ((who['logins'] as List?)?.isNotEmpty ?? false) return;
          }
          throw Exception(
            'The texts service didn\'t start. Is the phone online?',
          );
        },
      );
      if (result.error == null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Texts connected: recent texts show up in a minute'),
          ),
        );
        _reload();
      }
      return;
    }
    // Curated per bridge (_flowLabels): plain labels, best first, developer
    // options hidden; built-in-browser sign-ins only where we have one.
    final flows = [
      for (final MapEntry(key: id, value: (label, browser))
          in (_flowLabels[b.api.name] ?? const {}).entries)
        if (label != null && (!browser || CookieLoginPage.supported))
          if (b.flows.cast<Map>().where((f) => f['id'] == id).firstOrNull
              case final f?)
            (label: label, flow: f),
      // Flows a bridge adds later still show, under the bridge's own name.
      for (final f in b.flows.cast<Map>())
        if (!(_flowLabels[b.api.name]?.containsKey(f['id']) ?? false))
          (label: '${f['name']}', flow: f),
    ];
    if (flows.isEmpty) {
      await showOkAlertDialog(
        context: context,
        title: 'Connect ${b.displayName}',
        message:
            'Signing in to ${b.displayName} needs the LegacyChat app for '
            'Android or Windows, from github.com/ljlongwing/legacychat/releases. '
            'Once connected there, your chats show up here too.',
      );
      return;
    }
    final flow = flows.length == 1
        ? flows.single.flow
        : await showModalActionPopup<Map>(
            context: context,
            title: 'Connect ${b.displayName}',
            cancelLabel: 'Cancel',
            actions: [
              for (final f in flows)
                AdaptiveModalAction(label: f.label, value: f.flow),
            ],
          );
    if (flow == null || !mounted) return;
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _LoginFlowPage(
          api: b.api,
          title: b.displayName,
          flowId: flow['id'] as String,
          replaceLoginId: loginId,
        ),
      ),
    );
    if (ok == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('${b.displayName} connected')));
      // The bridge reports "connecting" for a moment after sign-in; look again.
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) _reload();
      });
    }
    _reload();
  }

  Future<void> _manage(_Bridge b, Map login) async {
    final texts =
        b.api.name == PhoneSmsBridge.bridgeName && PhoneSmsBridge.supported;
    final isDefault = texts && await LocalSms.isDefaultSms();
    if (!mounted) return;
    final action = await showModalActionPopup<String>(
      context: context,
      title: '${b.displayName}: ${login['name']}',
      cancelLabel: 'Cancel',
      actions: [
        AdaptiveModalAction(label: 'Reconnect', value: 'reconnect'),
        if (texts)
          AdaptiveModalAction(
            label: isDefault
                ? 'Choose another texting app'
                : "Make LegacyChat this phone's texting app",
            value: 'default',
          ),
        if (_networkHelp.containsKey(b.api.name))
          AdaptiveModalAction(label: 'Help', value: 'help'),
        AdaptiveModalAction(
          label: 'Disconnect',
          value: 'logout',
          isDestructive: true,
        ),
      ],
    );
    if (!mounted) return;
    if (action == 'reconnect') return _connect(b, loginId: '${login['id']}');
    if (action == 'help') return _showNetworkHelp(context, b);
    if (action == 'default') {
      if (isDefault) return LocalSms.defaultAppsSettings();
      final sure = await showOkCancelAlertDialog(
        context: context,
        title: "Make LegacyChat this phone's texting app?",
        message:
            'LegacyChat then receives and sends this phone\'s texts itself, '
            'and your current texting app (Google Messages, NextSMS…) stops '
            'getting new ones.\n\nRCS is off on this phone while LegacyChat '
            'is the texting app: no typing dots or read receipts from RCS, '
            'and photos go as regular picture messages (smaller).\n\n'
            'To switch back: open this menu again, or Android Settings → '
            'Apps → Default apps → SMS app.',
        okLabel: 'Continue',
        cancelLabel: 'Cancel',
      );
      if (sure == OkCancelResult.ok) await LocalSms.requestDefaultSms();
      return;
    }
    if (action != 'logout') return;
    final sure = await showOkCancelAlertDialog(
      context: context,
      title: 'Disconnect ${login['name']}?',
      message:
          'Your ${b.displayName} chats stop updating here. They stay on '
          '${b.displayName} itself.',
      okLabel: 'Disconnect',
      cancelLabel: 'Cancel',
      isDestructive: true,
    );
    if (sure != OkCancelResult.ok || !mounted) return;
    await showFutureLoadingDialog(
      context: context,
      future: () async {
        await b.api.post('logout/${Uri.encodeComponent('${login['id']}')}');
        // Disconnecting texts on the phone itself also stops its service.
        if (b.api.name == PhoneSmsBridge.bridgeName &&
            PhoneSmsBridge.supported) {
          await PhoneSmsBridge.disconnect();
        }
      },
    );
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !FluffyThemes.isColumnMode(context),
        centerTitle: FluffyThemes.isColumnMode(context),
        title: const Text('Networks'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _reload),
        ],
      ),
      body: FutureBuilder<List<_Bridge>>(
        future: _bridges,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Could not load networks: ${snap.error}'),
              ),
            );
          }
          final bridges = snap.data;
          if (bridges == null) {
            return const Center(child: CircularProgressIndicator.adaptive());
          }
          // Same centred card as the other settings pages: on a wide window
          // the buttons stay next to the names.
          return MaxWidthBody(
            child: Column(
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Text(
                    'Connect your own accounts on other networks. Their chats '
                    'appear alongside your Matrix chats on all your devices.',
                  ),
                ),
                for (final b in bridges)
                  _NetworkCard(
                    bridge: b,
                    onConnect: () => _connect(b),
                    onManage: (login) => _manage(b, login),
                  ),
                const SizedBox(height: 16),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// One network: its header, then its accounts joined to it by a tree line.
class _NetworkCard extends StatelessWidget {
  final _Bridge bridge;
  final VoidCallback onConnect;
  final void Function(Map login) onManage;
  const _NetworkCard({
    required this.bridge,
    required this.onConnect,
    required this.onManage,
  });

  static Color _stateColor(String? state) => switch (state) {
    'CONNECTED' || 'BACKFILLING' => Colors.green,
    'CONNECTING' || 'STARTING' => Colors.amber,
    _ => Colors.red,
  };

  /// The numbers blocked on the phone (our gmessages fork's /v3/lj/blocked).
  Future<void> _showBlocked(BuildContext context) async {
    final result = await showFutureLoadingDialog(
      context: context,
      future: () => bridge.api.get('lj/blocked'),
    );
    final list = (result.result?['blocked'] as List?)?.cast<Map>();
    if (list == null || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Blocked numbers (${list.length})'),
        content: SizedBox(
          width: 360,
          child: list.isEmpty
              ? const Text('Nothing is blocked on your phone.')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final b in list)
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.block),
                        title: Text('${b['name'] ?? b['number']}'),
                        subtitle: b['name'] == null || b['name'] == b['number']
                            ? null
                            : Text('${b['number']}'),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final logins = bridge.logins.cast<Map>().toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Material(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            ListTile(
              leading: _NetworkIcon(bridge),
              title: Text(
                bridge.displayName,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: logins.isEmpty ? const Text('Not connected') : null,
              trailing: logins.isEmpty
                  ? FilledButton.tonal(
                      onPressed: onConnect,
                      child: const Text('Connect'),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_networkHelp.containsKey(bridge.api.name))
                          IconButton(
                            tooltip: 'Help',
                            icon: const Icon(Icons.help_outline),
                            onPressed: () => _showNetworkHelp(context, bridge),
                          ),
                        if (bridge.api.name == 'gmessages')
                          IconButton(
                            tooltip: 'Blocked numbers',
                            icon: const Icon(Icons.block),
                            onPressed: () => _showBlocked(context),
                          ),
                        IconButton(
                          tooltip: 'Add another account',
                          icon: const Icon(Icons.add),
                          onPressed: onConnect,
                        ),
                      ],
                    ),
            ),
            for (final (i, login) in logins.indexed)
              InkWell(
                onTap: () => onManage(login),
                child: Padding(
                  padding: const EdgeInsets.only(left: 16, right: 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 40,
                        height: 56,
                        child: CustomPaint(
                          painter: _TreeLinePainter(
                            last: i == logins.length - 1,
                            color: theme.colorScheme.outlineVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _stateColor(login['state']?['state_event']),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${login['name'] ?? login['id']}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              _stateLabels[login['state']?['state_event']] ??
                                  '${login['state']?['state_event'] ?? ''}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.more_vert),
                        onPressed: () => onManage(login),
                      ),
                    ],
                  ),
                ),
              ),
            if (logins.isNotEmpty) const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }
}

/// The "└─" joining an account to its network's icon above it.
class _TreeLinePainter extends CustomPainter {
  final bool last;
  final Color color;
  const _TreeLinePainter({required this.last, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final x = size.width / 2, mid = size.height / 2;
    canvas.drawLine(Offset(x, 0), Offset(x, last ? mid : size.height), paint);
    canvas.drawLine(Offset(x, mid), Offset(size.width, mid), paint);
  }

  @override
  bool shouldRepaint(_TreeLinePainter old) =>
      old.last != last || old.color != color;
}

/// Runs one bridge login, one step at a time: forms, QR/emoji/code to show
/// while the bridge waits, and cookie sign-ins. Pops true when complete.
class _LoginFlowPage extends StatefulWidget {
  final BridgeApi api;
  final String title;
  final String flowId;
  final String? replaceLoginId;
  const _LoginFlowPage({
    required this.api,
    required this.title,
    required this.flowId,
    this.replaceLoginId,
  });

  @override
  State<_LoginFlowPage> createState() => _LoginFlowPageState();
}

class _LoginFlowPageState extends State<_LoginFlowPage> {
  String? _autoOpened;
  Map<String, dynamic>? _step;
  String? _loginId;
  String? _error;
  bool _busy = true;
  bool _finished = false;
  final _inputs = <String, TextEditingController>{};
  final _selects = <String, String>{};

  /// The newest code that came in while signing in. Leaving this page to read
  /// it would cancel the sign-in, so it's offered here.
  ({String code, String from})? _arrived;
  late final List<StreamSubscription<Event>> _codeSubs;

  void _checkForCode(Event event) {
    final code = VerificationCode.justArrived(event);
    if (code == null || !mounted) return;
    setState(
      () => _arrived = (code: code, from: event.room.getLocalizedDisplayname()),
    );
  }

  @override
  void initState() {
    super.initState();
    final client = widget.api.client;
    _codeSubs = [
      client.onTimelineEvent.stream.listen(_checkForCode),
      client.onDecryptedTimelineEvent.stream.listen(_checkForCode),
    ];
    final q = widget.replaceLoginId == null
        ? ''
        : '?login_id=${Uri.encodeQueryComponent(widget.replaceLoginId!)}';
    _run(() => widget.api.post('login/start/${widget.flowId}$q'));
  }

  @override
  void dispose() {
    for (final s in _codeSubs) {
      s.cancel();
    }
    if (!_finished && _loginId != null) {
      widget.api.post('login/cancel/$_loginId').ignore();
    }
    for (final c in _inputs.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Sends a request and shows whatever step the bridge answers with.
  Future<void> _run(Future<Map<String, dynamic>> Function() request) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final step = await request();
      if (!mounted) return;
      _loginId = step['login_id'] as String? ?? _loginId;
      for (final c in _inputs.values) {
        c.dispose();
      }
      _inputs.clear();
      _selects.clear();
      setState(() {
        _step = step;
        _busy = false;
      });
      _afterStep(step);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _busy = false;
      });
    }
  }

  String _stepPath(Map step) =>
      'login/step/$_loginId/${step['step_id']}/${step['type']}'
      '${step['txn_id'] == null ? '' : '?txn_id=${step['txn_id']}'}';

  void _afterStep(Map<String, dynamic> step) {
    switch (step['type']) {
      case 'complete':
        _finished = true;
        Navigator.of(context).pop(true);
      case 'display_and_wait':
        _wait(step);
      case 'cookies':
        final params = step['cookies'] as Map<String, dynamic>;
        if (CookieLoginPage.supported && CookieLoginPage.canAutomate(params)) {
          _openBrowser(step);
        }
    }
  }

  /// The bridge answers when the user acted on the phone (or the QR rotates).
  Future<void> _wait(Map<String, dynamic> step) async {
    while (mounted && identical(_step, step)) {
      try {
        final next = await widget.api.post(
          _stepPath(step),
          null,
          const Duration(minutes: 3),
        );
        if (!mounted || !identical(_step, step)) return;
        await _run(() async => next);
        return;
      } on BridgeException catch (e) {
        if (!e.isGatewayTimeout) {
          if (mounted) setState(() => _error = '$e');
          return;
        }
      } on TimeoutException {
        // ask again
      } catch (e) {
        if (mounted) setState(() => _error = '$e');
        return;
      }
    }
  }

  Future<void> _openRemote(Map<String, dynamic> step) async {
    final values = await Navigator.of(context).push<Map<String, String>>(
      MaterialPageRoute(
        builder: (_) => RemoteSignInPage(
          client: widget.api.client,
          title: widget.title,
          params: step['cookies'] as Map<String, dynamic>,
        ),
      ),
    );
    if (values == null || !mounted) return;
    await _run(() => widget.api.post(_stepPath(step), values));
  }

  Future<void> _openBrowser(Map<String, dynamic> step) async {
    final values = await Navigator.of(context).push<Map<String, String>>(
      MaterialPageRoute(
        builder: (_) => CookieLoginPage(
          title: widget.title,
          params: step['cookies'] as Map<String, dynamic>,
        ),
      ),
    );
    if (values == null || !mounted) return;
    await _run(() => widget.api.post(_stepPath(step), values));
  }

  void _submitFields(Map<String, dynamic> step, List fields) {
    final values = <String, String>{
      for (final f in fields)
        f['id'] as String:
            _selects[f['id']] ?? _inputs[f['id']]?.text.trim() ?? '',
    };
    for (final f in fields) {
      if (f['type'] == 'phone_number') {
        values[f['id']] = normalizePhone(values[f['id']]!);
      }
      if (f['type'] == '2fa_code') _arrived = null;
    }
    _run(() => widget.api.post(_stepPath(step), values));
  }

  // Select options: {value, label} from newer bridges, bare strings from
  // older ones (mautrix-meta/instagram's MFA picker).
  static String _optionValue(Object? o) =>
      o is Map ? '${o['value'] ?? ''}' : '${o ?? ''}';
  static String _optionLabel(Object? o) =>
      o is Map && o['label'] is String ? o['label'] as String : _optionValue(o);

  Widget _fieldsForm(Map<String, dynamic> step, List fields, String button) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final f in fields.cast<Map>()) ...[
          if (f['type'] == 'select')
            DropdownButtonFormField<String>(
              // Start on the bridge's default, else the first option: a blank
              // box read as broken ("Notification on another device" first).
              initialValue: _selects.putIfAbsent(
                f['id'] as String,
                () =>
                    f['default_value'] as String? ??
                    _optionValue((f['options'] as List?)?.firstOrNull),
              ),
              decoration: InputDecoration(labelText: '${f['name']}'),
              items: [
                for (final o in f['options'] as List? ?? const [])
                  DropdownMenuItem(
                    value: _optionValue(o),
                    child: Text(_optionLabel(o)),
                  ),
              ],
              onChanged: (v) => _selects[f['id'] as String] = v ?? '',
            )
          else
            TextField(
              controller: _inputs.putIfAbsent(
                f['id'] as String,
                () => TextEditingController(
                  text: f['default_value'] as String? ?? '',
                ),
              ),
              obscureText: f['type'] == 'password',
              autocorrect: false,
              // Enter moves to the next field; on the last one it submits.
              textInputAction: identical(f, fields.last)
                  ? TextInputAction.done
                  : TextInputAction.next,
              onSubmitted: identical(f, fields.last)
                  ? (_) => _submitFields(step, fields)
                  : null,
              keyboardType: switch (f['type']) {
                'email' => TextInputType.emailAddress,
                'phone_number' => TextInputType.phone,
                'url' || 'domain' => TextInputType.url,
                '2fa_code' => TextInputType.number,
                _ => TextInputType.text,
              },
              decoration: InputDecoration(
                labelText: '${f['name'] ?? f['id']}',
                helperText: (f['description'] as String?)?.isEmpty ?? true
                    ? null
                    : f['description'] as String,
                hintText: f['type'] == 'phone_number' ? '+1…' : null,
              ),
            ),
          if (_arrived case final arrived? when f['type'] == '2fa_code') ...[
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: () {
                _inputs[f['id']]!.text = arrived.code;
                if (fields.length == 1) _submitFields(step, fields);
              },
              child: Text('Use code ${arrived.code} from ${arrived.from}'),
            ),
          ],
          const SizedBox(height: 12),
        ],
        FilledButton(
          onPressed: () => _submitFields(step, fields),
          child: Text(button),
        ),
      ],
    );
  }

  Widget _stepBody(Map<String, dynamic> step) {
    final theme = Theme.of(context);
    switch (step['type']) {
      case 'user_input':
        return _fieldsForm(
          step,
          step['user_input']?['fields'] as List? ?? const [],
          'Continue',
        );
      case 'display_and_wait':
        final d = step['display_and_wait'] as Map? ?? const {};
        final data = d['data'] as String? ?? '';
        return Column(
          children: [
            switch (d['type']) {
              'qr' => Container(
                color: Colors.white,
                padding: const EdgeInsets.all(16),
                constraints: const BoxConstraints(maxWidth: 320),
                child: PrettyQrView.data(data: data),
              ),
              'emoji' => Text(data, style: const TextStyle(fontSize: 96)),
              'code' => SelectableText(
                data,
                style: theme.textTheme.displaySmall?.copyWith(
                  fontFamily: 'monospace',
                  letterSpacing: 4,
                ),
              ),
              _ => const SizedBox.shrink(),
            },
            const SizedBox(height: 24),
            const CircularProgressIndicator.adaptive(),
          ],
        );
      case 'cookies':
        final params = step['cookies'] as Map<String, dynamic>;
        if (CookieLoginPage.supported && CookieLoginPage.canAutomate(params)) {
          // A hidden step (Google Messages' security check) needs no typing:
          // open it once without waiting for a tap.
          if (params['hidden'] == true && _autoOpened != step['step_id']) {
            _autoOpened = step['step_id'] as String?;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _openBrowser(step);
            });
          }
          return FilledButton(
            onPressed: () => _openBrowser(step),
            child: const Text('Open sign-in page'),
          );
        }
        // Web: the sign-in page runs on the server, shown in a window here.
        if (kIsWeb && signinAvailable) {
          if (params['hidden'] == true && _autoOpened != step['step_id']) {
            _autoOpened = step['step_id'] as String?;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _openRemote(step);
            });
          }
          return FilledButton(
            onPressed: () => _openRemote(step),
            child: const Text('Open sign-in page'),
          );
        }
        // Linux, or values only a browser's network log shows. Never
        // ask people to copy cookies out of developer tools (LJ, 12-16).
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${widget.title} wants you to finish signing in on its own page '
              'in a browser window, which this version of LegacyChat can\'t '
              'open.\n\n'
              'Do this once in the LegacyChat app for Android or Windows: '
              'Settings → Networks → ${widget.title} → Connect. After that, '
              '${widget.title} works here too.',
            ),
            const SizedBox(height: 24),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Close'),
            ),
          ],
        );
      default:
        return Text('This step (${step['type']}) is not supported here yet.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final step = _step;
    // A cookies step's text is written for the bot ("paste a cURL command").
    final instructions = step?['type'] == 'cookies'
        ? null
        : step?['instructions'] as String?;
    return Scaffold(
      appBar: AppBar(title: Text('Connect ${widget.title}')),
      body: MaxWidthBody(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (instructions != null && instructions.isNotEmpty) ...[
                Text(
                  instructions,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                const SizedBox(height: 24),
              ],
              if (_error != null) ...[
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                const SizedBox(height: 12),
                // A wrong code or password: the bridge usually lets you try again.
                if (step?['type'] == 'user_input') ...[
                  _stepBody(step!),
                  const SizedBox(height: 12),
                ],
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Close'),
                ),
              ] else if (_busy || step == null)
                const Center(child: CircularProgressIndicator.adaptive())
              else
                _stepBody(step),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _showNetworkHelp(BuildContext context, _Bridge b) => showDialog(
  context: context,
  builder: (context) => AlertDialog(
    title: Text('${b.displayName} help'),
    content: SingleChildScrollView(
      child: SelectableText(_networkHelp[b.api.name] ?? ''),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('OK'),
      ),
    ],
  ),
);
