// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/chat_reminders.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/lock_screen.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_shortcuts_new/flutter_shortcuts_new.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' show Logs;
import 'package:provider/provider.dart';

class AppLockWidget extends StatefulWidget {
  const AppLockWidget({
    required this.child,
    required this.pincode,
    required this.useBiometrics,
    required this.isLoggedIn,
    super.key,
  });

  final bool isLoggedIn, useBiometrics;
  final String? pincode;
  final Widget child;

  @override
  State<AppLockWidget> createState() => AppLock();
}

class AppLock extends State<AppLockWidget> with WidgetsBindingObserver {
  String? _pincode;
  bool _isLocked = false;
  bool _useBiometrics = false;
  bool _triedAutoBiometrics = false;
  bool _paused = false;
  bool get isActive => isUsable(_pincode) && !_paused;

  /// LJ fork: a drawn pattern is stored as "p" and its dots, like "p14789".
  bool get isPattern => _pincode?.startsWith('p') ?? false;

  static bool isUsable(String? pincode) =>
      pincode != null && RegExp(r'^p?\d{4,}$').hasMatch(pincode);

  /// LJ fork: with the lock on, notifications show no names or text. Turning
  /// it on also clears what is already out there.
  static Future<void> hideDetails(bool hide) async {
    if (AppSettings.appLockOn.value == hide) return;
    await AppSettings.appLockOn.setItem(hide);
    if (!hide) return;
    try {
      forgetScheduledReminders();
      await FlutterLocalNotificationsPlugin().cancelAll();
      if (PlatformInfos.isAndroid) {
        await FlutterShortcuts().clearShortcutItems();
      }
    } catch (e, s) {
      Logs().w('Could not clear notifications for the app lock', e, s);
    }
  }

  bool get useBiometrics => _useBiometrics;

  @override
  void initState() {
    _useBiometrics = widget.useBiometrics;
    _pincode = widget.pincode;
    _isLocked = isActive;
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback(_checkLoggedIn);
    if (isActive && useBiometrics) unlockWithBiometrics();
  }

  Future<void> _checkLoggedIn(_) async {
    if (widget.isLoggedIn) return;

    await changePincode(null);
    setState(() {
      _isLocked = false;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (isActive && state == AppLifecycleState.hidden && !_isLocked) {
      showLockScreen();
    }
    if (_isLocked &&
        state == AppLifecycleState.resumed &&
        useBiometrics &&
        !_triedAutoBiometrics) {
      unlockWithBiometrics();
    }
  }

  bool get isLocked => _isLocked;

  Future<void> changeUseBiometrics(bool useBiometrics) async {
    await const FlutterSecureStorage().write(
      key: 'chat.fluffy.use_biometrics',
      value: useBiometrics.toString(),
    );
    _useBiometrics = useBiometrics;
    return;
  }

  Future<void> changePincode(String? pincode) async {
    await hideDetails(isUsable(pincode));
    await const FlutterSecureStorage().write(
      key: 'chat.fluffy.app_lock',
      value: pincode,
    );
    _pincode = pincode;
    return;
  }

  Future<bool> unlockWithBiometrics() async {
    _triedAutoBiometrics = true;
    final localAuth = LocalAuthentication();
    final bool unlocked;
    try {
      unlocked = await localAuth.authenticate(
        localizedReason: 'Please authenticate to unlock the app.',
        persistAcrossBackgrounding: true,
        biometricOnly: true,
      );
    } on LocalAuthException {
      // E.g. biometric lockout. The user can still unlock with the PIN.
      return false;
    }
    if (unlocked) {
      setState(() {
        _isLocked = false;
        _triedAutoBiometrics = false;
      });
    }
    return unlocked;
  }

  bool unlock(String pincode) {
    final isCorrect = pincode == _pincode;
    if (isCorrect) {
      setState(() {
        _isLocked = false;
      });
    }
    return isCorrect;
  }

  void showLockScreen() => setState(() {
    _isLocked = true;
    // Offer the fingerprint again, also after unlocking with the PIN.
    _triedAutoBiometrics = false;
  });

  Future<T> pauseWhile<T>(Future<T> future) async {
    _paused = true;
    try {
      return await future;
    } finally {
      _paused = false;
    }
  }

  static AppLock of(BuildContext context) =>
      Provider.of<AppLock>(context, listen: false);

  @override
  Widget build(BuildContext context) => Provider<AppLock>(
    create: (_) => this,
    child: Stack(
      fit: StackFit.expand,
      children: [widget.child, if (isLocked) const LockScreen()],
    ),
  );
}
