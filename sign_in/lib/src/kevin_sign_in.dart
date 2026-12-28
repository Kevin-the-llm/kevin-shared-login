import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:kevin_shared_login/kevin_shared_login.dart';

import 'android_phone.dart';
import 'kevin_account.dart';
import 'kevin_session.dart';
import 'server_cas.dart';
import 'sign_in_settings.dart';

/// Whether somebody is signed in, and everything that changes it. Made once in
/// main(), also when another Kevin app starts this one without a screen.
class KevinSignIn extends ChangeNotifier {
  KevinSignIn(this.account) {
    _isVisible = !onAndroid || _isOnScreen(WidgetsBinding.instance.lifecycleState);
    _lifecycle = AppLifecycleListener(onStateChange: _changeVisibility);
    unawaited(account.sharedLogin?.startLending(_makeLender()));
    _watchSession();
    if (session == null) {
      _isFirstLook = account.sharedLogin != null;
      _lookForLogin();
    }
  }

  /// Reads the login from the last time.
  static Future<KevinSignIn> start(SignInSettings settings) async =>
      KevinSignIn(await KevinAccount.start(settings));

  /// Signed out, with nothing kept and no other Kevin apps. For an app's tests,
  /// which have no Android to ask.
  factory KevinSignIn.inMemory(SignInSettings settings) =>
      KevinSignIn(KevinAccount.inMemory(settings));

  final KevinAccount account;
  late final AppLifecycleListener _lifecycle;

  /// False while the phone runs this without a screen, to lend a login.
  bool _isVisible = false;

  /// Asking the other Kevin apps for a login. True when it opened this app.
  Future<bool>? _borrowing;

  /// Meanwhile another app can still have a login, which must not come back.
  bool _isSigningOut = false;

  /// Two logins at the same time would mix up whose data is kept.
  bool _isSigningIn = false;

  bool _isFirstLook = false;
  bool _isDemo = false;
  String? _borrowProblem;

  /// The person's session. Null shows sign-in or the demo.
  KevinSession? get session => account.session;

  bool get isDemo => _isDemo;

  /// True from the start until the other apps have answered for the first time.
  /// The sign-in screen would only flash by.
  bool get isFirstLook => _isFirstLook;

  /// Why another app's login could not be used, for the sign-in screen.
  String? get borrowProblem => _borrowProblem;

  String get appName => account.settings.appName;

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  bool _isOnScreen(AppLifecycleState? state) =>
      state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;

  void _changeVisibility(AppLifecycleState state) {
    _isVisible = !onAndroid || _isOnScreen(state);
    _lookForLogin();
  }

  /// Opens the app with the login of another Kevin app, if there is one. Only
  /// while the person looks at the app: after a sign-out of all the apps, one in
  /// the background must not find a login that is about to end.
  void _lookForLogin() {
    if (!_isVisible || _isSigningOut || _isSigningIn || _isDemo) return;
    if (session != null || _borrowing != null || account.sharedLogin == null) return;
    _borrowing = _borrowLogin().whenComplete(() => _borrowing = null);
  }

  Future<bool> _borrowLogin() async {
    final result = await account.borrowLogin();
    _isFirstLook = false;
    _borrowProblem = _wordsFor(result);
    if (result == BorrowResult.borrowed) _showSession();
    notifyListeners();
    return result == BorrowResult.borrowed;
  }

  String? _wordsFor(BorrowResult result) => switch (result) {
    BorrowResult.borrowed || BorrowResult.nothing => null,
    BorrowResult.notHome =>
      "You are signed in to another Kevin app, but Kevin can't be reached. Are you at home or on "
          'the VPN?',
    BorrowResult.notAllowed =>
      "The account of your other Kevin apps can't use $appName. Sign in with another one.",
    BorrowResult.noService =>
      "You are signed in to another Kevin app, but your Kevin server doesn't have $appName yet. "
          'Turn it on there, then open this app again.',
  };

  void _showSession() {
    _isDemo = false;
    _borrowProblem = null;
    _watchSession();
  }

  void _watchSession() {
    final watched = session;
    watched?.onEnded = () => _endSession(watched);
  }

  /// The login has ended. Another Kevin app may have a newer one.
  void _endSession(KevinSession ended) {
    // A slow call can fail after a sign-out, or after a new sign-in.
    if (_isSigningOut || session != ended) return;
    account.session = null;
    notifyListeners();
    _lookForLogin();
  }

  /// Signs in. Throws why it didn't work.
  Future<void> signIn(String typedAddress, String email, String password) async {
    _isSigningIn = true;
    try {
      final hasBorrowed = await _borrowing ?? false;
      if (hasBorrowed) return;
      await account.signIn(typedAddress, email, password);
    } finally {
      _isSigningIn = false;
    }
    _showSession();
    notifyListeners();
  }

  Future<ServerCas> usePhoneCas(bool on) => account.usePhoneCas(on);

  void startDemo() {
    _isDemo = true;
    notifyListeners();
  }

  /// How many changes would be lost by signing out now, here and in the other
  /// Kevin apps.
  Future<int> countWaitingChanges() async {
    if (_isDemo) return 0;
    final ownCount = await account.settings.countWaitingChanges();
    final otherCount = await account.sharedLogin?.countOtherWaitingChanges() ?? 0;
    return ownCount + otherCount;
  }

  /// Signs out this app and the other Kevin apps on the phone, or ends the demo.
  /// Returns false when another app gave no answer.
  Future<bool> signOut() async {
    if (_isDemo) {
      _isDemo = false;
      notifyListeners();
      _lookForLogin();
      return true;
    }
    _isSigningOut = true;
    try {
      await _signOutHere();
      final stillSignedIn = await account.sharedLogin?.signOutOthers() ?? const [];
      return stillSignedIn.isEmpty;
    } finally {
      _isSigningOut = false;
    }
  }

  Future<void> _signOutHere() async {
    await account.signOut();
    notifyListeners();
  }

  /// How this app answers the other Kevin apps.
  LoginLender _makeLender() => LoginLender(
    lend: account.lendLogin,
    countWaitingChanges: () async =>
        session == null ? 0 : await account.settings.countWaitingChanges(),
    signOut: _signOutForOtherApp,
  );

  Future<void> _signOutForOtherApp() async {
    await _borrowing;
    if (session == null) return;
    _isSigningOut = true;
    try {
      await _signOutHere();
    } finally {
      _isSigningOut = false;
    }
  }
}
