// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/gif_picker.dart';
import 'package:fluffychat/pages/chat_list/recent_searches.dart';
import 'package:fluffychat/utils/always_notify.dart';
import 'package:fluffychat/utils/chat_reminders.dart';
import 'package:fluffychat/utils/client_manager.dart';
import 'package:fluffychat/utils/failed_sends.dart';
import 'package:fluffychat/utils/init_with_restore.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_file_extension.dart';
import 'package:fluffychat/utils/mcp_server.dart';
import 'package:fluffychat/utils/notifications/background_push.dart';
import 'package:fluffychat/utils/notifications/cancel_notifications_on_sync.dart';
import 'package:fluffychat/utils/notifications/notification_background_handler.dart';
import 'package:fluffychat/utils/notifications/push_helper.dart';
import 'package:fluffychat/utils/notifications/show_local_notification.dart';
import 'package:fluffychat/utils/outbox.dart';
import 'package:fluffychat/utils/phone_chat_sync.dart';
import 'package:fluffychat/utils/phone_sms_bridge.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/raise_window.dart'
    if (dart.library.js_interop) 'package:fluffychat/utils/web_stubs.dart';
import 'package:fluffychat/utils/room_hide_extension.dart';
import 'package:fluffychat/utils/signed_out_networks.dart';
import 'package:fluffychat/utils/transcribe.dart';
import 'package:fluffychat/utils/uia_request_manager.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/fluffy_chat_app.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/unread_rooms_badge.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../config/setting_keys.dart';
import '../pages/key_verification/key_verification_dialog.dart';
import '../utils/account_bundles.dart';

class Matrix extends StatefulWidget {
  final Widget? child;

  final List<Client> clients;

  final Map<String, String>? queryParameters;

  final SharedPreferences store;

  const Matrix({
    this.child,
    required this.clients,
    required this.store,
    this.queryParameters,
    super.key,
  });

  @override
  MatrixState createState() => MatrixState();

  /// Returns the (nearest) Client instance of your application.
  static MatrixState of(BuildContext context) =>
      Provider.of<MatrixState>(context, listen: false);
}

class MatrixState extends State<Matrix> {
  int _activeClient = -1;
  String? activeBundle;

  SharedPreferences get store => widget.store;

  BackgroundPush? backgroundPush;

  final ValueNotifier<String?> activeCallRoomId = ValueNotifier(null);
  final ValueNotifier<CallPosition> callPosition = ValueNotifier(
    CallPosition.fullScreen,
  );

  Client get client {
    if (_activeClient < 0 || _activeClient >= widget.clients.length) {
      return currentBundle!.first!;
    }
    return widget.clients[_activeClient];
  }

  bool get isMultiAccount => widget.clients.length > 1;

  int getClientIndexByMatrixId(String matrixId) =>
      widget.clients.indexWhere((client) => client.userID == matrixId);

  void setActiveClient(Client? cl) {
    final i = widget.clients.indexWhere((c) => c == cl);
    if (i != -1) {
      _activeClient = i;
    } else {
      Logs().w('Tried to set an unknown client ${cl!.userID} as active');
    }
  }

  List<Client?>? get currentBundle {
    if (!hasComplexBundles) {
      return List.from(widget.clients);
    }
    final bundles = accountBundles;
    if (bundles.containsKey(activeBundle)) {
      return bundles[activeBundle];
    }
    return bundles.values.first;
  }

  Map<String?, List<Client?>> get accountBundles {
    final resBundles =
        <String?, List<({Client? client, AccountBundle? bundle})>>{};
    for (var i = 0; i < widget.clients.length; i++) {
      final bundles = widget.clients[i].accountBundles;
      for (final bundle in bundles) {
        if (bundle.name == null) {
          continue;
        }
        resBundles[bundle.name] ??= [];
        resBundles[bundle.name]!.add((
          client: widget.clients[i],
          bundle: bundle,
        ));
      }
    }
    for (final b in resBundles.values) {
      b.sort(
        (a, b) => a.bundle!.priority == null
            ? 1
            : b.bundle!.priority == null
            ? -1
            : a.bundle!.priority!.compareTo(b.bundle!.priority!),
      );
    }
    return resBundles.map(
      (k, v) => MapEntry(k, v.map((vv) => vv.client).toList()),
    );
  }

  bool get hasComplexBundles => accountBundles.values.any((v) => v.length > 1);

  Client? _loginClientCandidate;

  AudioPlayer? audioPlayer;
  final ValueNotifier<String?> voiceMessageEventId = ValueNotifier(null);

  Future<Client> getLoginClient() async {
    if (widget.clients.isNotEmpty && !client.isLogged()) {
      return client;
    }
    final candidate = _loginClientCandidate ??=
        await ClientManager.createClient(
            '${AppSettings.applicationName.value}-${DateTime.now().millisecondsSinceEpoch}',
            store,
          )
          ..onLoginStateChanged.stream
              .where((l) => l == LoginState.loggedIn)
              .first
              .then((_) {
                if (!widget.clients.contains(_loginClientCandidate)) {
                  widget.clients.add(_loginClientCandidate!);
                }
                ClientManager.addClientNameToStore(
                  _loginClientCandidate!.clientName,
                  store,
                );
                _registerSubs(_loginClientCandidate!.clientName);
                setActiveClient(_loginClientCandidate);
                _loginClientCandidate = null;
                FluffyChatApp.router.go('/backup');
              });
    if (widget.clients.isEmpty) widget.clients.add(candidate);
    return candidate;
  }

  Client? getClientByName(String name) =>
      widget.clients.firstWhereOrNull((c) => c.clientName == name);

  final onRoomKeyRequestSub = <String, StreamSubscription>{};
  final onKeyVerificationRequestSub = <String, StreamSubscription>{};
  final onNotification = <String, StreamSubscription>{};
  final onReceipts = <String, StreamSubscription>{};
  final onOutbox = <String, StreamSubscription>{};
  final onFailedSends = <String, StreamSubscription>{};
  final onLogoutSub = <String, StreamSubscription<LoginState>>{};
  final onUiaRequest = <String, StreamSubscription<UiaRequest>>{};

  String? _cachedPassword;
  Timer? _cachedPasswordClearTimer;

  String? get cachedPassword => _cachedPassword;

  set cachedPassword(String? p) {
    Logs().d('Password cached');
    _cachedPasswordClearTimer?.cancel();
    _cachedPassword = p;
    _cachedPasswordClearTimer = Timer(const Duration(minutes: 10), () {
      _cachedPassword = null;
      Logs().d('Cached Password cleared');
    });
  }

  String? get activeRoomId {
    final route = FluffyChatApp.router.routeInformationProvider.value.uri.path;
    if (!route.startsWith('/rooms/')) return null;
    return route.split('/')[2];
  }

  @override
  void initState() {
    super.initState();
    Outbox.init(store);
    FailedSends.init(store);
    _listener = AppLifecycleListener(onStateChange: didChangeAppLifecycleState);
    initMatrix();
  }

  AppLifecycleListener? _listener;
  AppLifecycleState? _lifecycleState;

  /// LJ fork: sessions signed in before the rename are still called
  /// "FluffyChat windows" etc. in everyone's device lists; fix this one's.
  Future<void> _renameFluffyChatDevice(Client c) async {
    try {
      final id = c.deviceID;
      if (id == null) return;
      final name = (await c.getDevice(id)).displayName;
      if (name == null || !name.startsWith('FluffyChat')) return;
      await c.updateDevice(
        id,
        displayName: name.replaceFirst('FluffyChat', 'LegacyChat'),
      );
    } catch (_) {} // offline: try again next start
  }

  void _registerSubs(String name) {
    final c = getClientByName(name);
    if (c == null) {
      Logs().w(
        'Attempted to register subscriptions for non-existing client $name',
      );
      return;
    }
    _renameFluffyChatDevice(c);
    PhoneChatSync.start(c);
    PhoneSmsBridge.refresh(c);
    onRoomKeyRequestSub[name] ??= c.onRoomKeyRequest.stream.listen((
      RoomKeyRequest request,
    ) async {
      if (widget.clients.any(
        ((cl) =>
            cl.userID == request.requestingDevice.userId &&
            cl.identityKey == request.requestingDevice.curve25519Key),
      )) {
        Logs().i(
          '[Key Request] Request is from one of our own clients, forwarding the key...',
        );
        await request.forwardKey();
      }
    });
    onKeyVerificationRequestSub[name] ??= c.onKeyVerificationRequest.stream
        .listen((KeyVerification request) async {
          var hidPopup = false;
          request.onUpdate = () {
            if (!hidPopup &&
                {
                  KeyVerificationState.done,
                  KeyVerificationState.error,
                }.contains(request.state)) {
              FluffyChatApp.router.pop('dialog');
            }
            hidPopup = true;
          };
          request.onUpdate = null;
          hidPopup = true;
          await KeyVerificationDialog(request: request).show(
            FluffyChatApp.router.routerDelegate.navigatorKey.currentContext ??
                context,
          );
        });
    onOutbox[name] ??= Outbox.attach(c);
    onFailedSends[name] ??= FailedSends.attach(
      c,
      (roomId) =>
          _lifecycleState == AppLifecycleState.resumed &&
          (c.getRoomById(RoomId(roomId))?.contactRoomIds ?? {roomId}).contains(
            activeRoomId,
          ),
    );
    onLogoutSub[name] ??= c.onLoginStateChanged.stream
        .where((state) => state == LoginState.loggedOut)
        .listen((_) {
          final loggedInWithMultipleClients = widget.clients.length > 1;

          _cancelSubs(c.clientName);
          widget.clients.remove(c);
          ClientManager.removeClientNameFromStore(c.clientName, store);
          InitWithRestoreExtension.deleteSessionBackup(name);
          RecentSearches.clear();

          if (loggedInWithMultipleClients) {
            final snackbarContext =
                FluffyChatApp
                    .router
                    .routerDelegate
                    .navigatorKey
                    .currentContext ??
                context;

            if (!snackbarContext.mounted) return;
            final l10n = L10n.of(snackbarContext);
            ScaffoldMessenger.of(
              snackbarContext,
            ).showSnackBar(SnackBar(content: Text(l10n.oneClientLoggedOut)));
            return;
          }
          FluffyChatApp.router.go('/');
        });
    onUiaRequest[name] ??= c.onUiaRequest.stream.listen(uiaRequestHandler);
    final flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();
    if (PlatformInfos.isDesktop) LegacyMcp.apply(c);
    if (PlatformInfos.isWeb || PlatformInfos.isDesktop) {
      c.onSync.stream.first.then((s) {
        if (kIsWeb) {
          WebFlutterLocalNotificationsPlugin().requestNotificationsPermission();
        }
        onNotification[name] ??= c.onNotification.stream.listen(
          (event) => showLocalNotification(
            event,
            // ignore: use_build_context_synchronously
            context: context,
            activeRoomId: activeRoomId,
            setActiveClient: setActiveClient,
          ),
        );
      });
    }
    onReceipts[name] ??= c.onSync.stream.listen((syncUpdate) {
      cancelNotificationsOnSync(
        syncUpdate,
        c,
        // ignore: use_build_context_synchronously
        L10n.of(context),
        flutterLocalNotificationsPlugin,
      );
      markHiddenArchivedRoomsRead(c);
      wakeSnoozedRooms(c);
      // ignore: use_build_context_synchronously
      handleChatReminders(c, L10n.of(context));
      notifySignedOutNetworks(c);
      GifPicker.probeProxy(c);
      probeTranscribe(c);
      // LJ fork: keep the launcher badge in step while the app is running.
      updateAppBadge(unreadMessageCount(c.rooms));
    });
  }

  void _cancelSubs(String name) {
    onRoomKeyRequestSub[name]?.cancel();
    onRoomKeyRequestSub.remove(name);
    onKeyVerificationRequestSub[name]?.cancel();
    onKeyVerificationRequestSub.remove(name);
    onLogoutSub[name]?.cancel();
    onLogoutSub.remove(name);
    onNotification[name]?.cancel();
    onNotification.remove(name);
    onReceipts[name]?.cancel();
    onReceipts.remove(name);
    onOutbox[name]?.cancel();
    onOutbox.remove(name);
    onFailedSends[name]?.cancel();
    onFailedSends.remove(name);
  }

  Future<void> initMatrix() async {
    if (PlatformInfos.isMobile) {
      backgroundPush = BackgroundPush(
        this,
        onFcmError: (errorMsg, {Uri? link}) async {
          final context =
              FluffyChatApp.router.routerDelegate.navigatorKey.currentContext ??
              this.context;
          if (!context.mounted) return;
          final result = await showOkCancelAlertDialog(
            context: context,
            title: L10n.of(context).pushNotificationsNotAvailable,
            message: errorMsg,
            okLabel: link == null
                ? L10n.of(context).ok
                : L10n.of(context).learnMore,
            cancelLabel: L10n.of(context).doNotShowAgain,
          );
          if (result == OkCancelResult.ok && link != null) {
            launchUrlString(
              link.toString(),
              mode: LaunchMode.externalApplication,
            );
          }
          if (result == OkCancelResult.cancel) {
            await AppSettings.showNoGoogle.setItem(true);
          }
        },
      );
    }
    if (backgroundPush == null) {
      await FlutterLocalNotificationsPlugin().initialize(
        settings: InitializationSettings(
          linux: LinuxInitializationSettings(
            defaultActionName: FluffyChatNotificationActions.open.name,
          ),
          windows: ClientManager.windowsNotificationSettings,
          macOS: DarwinInitializationSettings(
            notificationCategories: [
              messageNotificationCategory(
                await lookupL10n(PlatformDispatcher.instance.locale),
              ),
            ],
          ),
          iOS: const DarwinInitializationSettings(),
          android: const AndroidInitializationSettings('notifications_icon'),
        ),
        onDidReceiveNotificationResponse: (response) {
          // Windows reports a click on the toast itself as an "action" whose
          // id is the payload: treat anything but our own actions as a click.
          if (response.notificationResponseType ==
                  NotificationResponseType.selectedNotificationAction &&
              !FluffyChatNotificationActions.values.any(
                (a) => a.name == response.actionId,
              )) {
            response = NotificationResponse(
              notificationResponseType:
                  NotificationResponseType.selectedNotification,
              id: response.id,
              payload: response.payload,
              data: response.data,
            );
          }
          if (response.notificationResponseType ==
              NotificationResponseType.selectedNotification) {
            raiseAppWindow();
          }
          notificationTap(
            response,
            clients: widget.clients,
            router: FluffyChatApp.router,
            l10n: null,
          );
        },
      );
      // A tap or action on a notification may have launched the app:
      FlutterLocalNotificationsPlugin()
          .getNotificationAppLaunchDetails()
          .then((details) {
            final response = details?.notificationResponse;
            if (details?.didNotificationLaunchApp != true || response == null) {
              return null;
            }
            return notificationTap(
              response,
              clients: widget.clients,
              router: FluffyChatApp.router,
              l10n: null,
            );
          })
          .catchError(
            (e, s) => Logs().w('Unable to handle launch notification', e, s),
          );
    }

    for (final c in widget.clients) {
      _registerSubs(c.clientName);
    }
  }

  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasDetached = _lifecycleState == AppLifecycleState.detached;
    _lifecycleState = state;
    if (wasDetached) {
      backgroundPush?.openRoomFromNotification(newActivity: true);
    }
    final foreground = state == AppLifecycleState.resumed;
    // LJ fork: optionally keep syncing in the background, so the screen is
    // current on opening. Android may freeze the app meanwhile, leaving a
    // dead request: after a real absence, start a fresh sync on resume.
    final keep = AppSettings.syncInBackground.value;
    if (state == AppLifecycleState.paused) _pausedAt ??= DateTime.now();
    final restart =
        foreground &&
        keep &&
        _pausedAt != null &&
        DateTime.now().difference(_pausedAt!) > const Duration(seconds: 15);
    if (foreground) _pausedAt = null;
    for (final client in widget.clients) {
      client.syncPresence = state == AppLifecycleState.resumed
          ? null
          : PresenceType.unavailable;
      if (PlatformInfos.isMobile) {
        if (restart) {
          client.abortSync().then((_) => client.backgroundSync = true);
        } else {
          client.backgroundSync = foreground || keep;
        }
        client.requestHistoryOnLimitedTimeline = !foreground;
        Logs().v('Set background sync to', foreground || keep);
      }
    }
  }

  DateTime? _pausedAt;

  @override
  void dispose() {
    _listener?.dispose();

    for (final sub in onRoomKeyRequestSub.values) {
      sub.cancel();
    }
    for (final sub in onKeyVerificationRequestSub.values) {
      sub.cancel();
    }
    for (final sub in onLogoutSub.values) {
      sub.cancel();
    }
    for (final sub in onNotification.values) {
      sub.cancel();
    }
    for (final sub in onUiaRequest.values) {
      sub.cancel();
    }
    for (final sub in onReceipts.values) {
      sub.cancel();
    }
    for (final sub in onOutbox.values) {
      sub.cancel();
    }
    onOutbox.clear();
    for (final sub in onFailedSends.values) {
      sub.cancel();
    }
    onFailedSends.clear();
    onRoomKeyRequestSub.clear();
    onKeyVerificationRequestSub.clear();
    onLogoutSub.clear();
    onNotification.clear();
    onUiaRequest.clear();

    voiceMessageEventId.dispose();

    // Otherwise the clients keep syncing and hold their http connections
    // (e.g. integration tests restart the app in the same process):
    for (final client in widget.clients) {
      client.dispose(closeDatabase: false);
      client.httpClient.close();
    }

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Provider(create: (_) => this, child: widget.child);
  }

  Future<void> dehydrateAction(BuildContext context) async {
    final l10n = L10n.of(context);
    final response = await showOkCancelAlertDialog(
      context: context,
      isDestructive: true,
      title: l10n.dehydrate,
      message: l10n.dehydrateWarning,
    );
    if (response != OkCancelResult.ok) {
      return;
    }
    if (!context.mounted) return;
    final result = await showFutureLoadingDialog(
      context: context,
      future: client.exportDump,
    );
    final export = result.result;
    if (export == null) return;

    final exportBytes = Uint8List.fromList(const Utf8Codec().encode(export));

    final exportFileName =
        'legacychat-export-${DateFormat(DateFormat.YEAR_MONTH_DAY).format(DateTime.now())}.legacybackup';

    final file = MatrixFile(bytes: exportBytes, name: exportFileName);
    if (!context.mounted) return;
    file.save(context);
  }
}

enum CallPosition { fullScreen, top }
