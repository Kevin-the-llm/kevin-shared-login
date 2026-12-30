// One sign-in for all the Kevin apps on a phone.
//
// The app where the person signed in keeps the login. The others ask it for a
// short-lived access token (LoginProvider.kt), so only one app ever renews.
import 'dart:convert';

import 'package:flutter/services.dart';

const _channel = MethodChannel('io.github.kevin_the_llm/shared_login');

const _kevinApp = 'io.github.kevin_the_llm.kevin';

/// The apps that share a login, in the order they are asked. The same list is
/// in KevinApps.kt.
const kevinApps = [
  _kevinApp,
  'io.github.kevin_the_llm.kevinmail',
  'io.github.kevin_the_llm.kevincalendar',
  'io.github.kevin_the_llm.kevintexts',
  'io.github.kevin_the_llm.kevintasks',
  'io.github.kevin_the_llm.kevinmaps',
];

/// Longer than the 20 seconds that the other app takes at most.
const _longestWait = Duration(seconds: 25);

enum BorrowStatus {
  lent,

  /// No other app has a login. Show the sign-in screen.
  signedOut,

  /// The other app is signed in, but Kevin's server can't be reached.
  notHome,

  /// The other app is there, but could not lend just now.
  tryAgain,
}

/// A login from another app. Keep the token and the picture key in memory only.
class LentLogin {
  const LentLogin({
    required this.accessToken,
    required this.kevinAddress,
    required this.trustsPhoneCas,
    required this.loginId,
    this.pictureKey,
  });

  final String accessToken;

  /// Kevin's own address, like https://kevin.example.com.
  final String kevinAddress;

  /// True when the person trusts the CA certificates installed on the phone.
  final bool trustsPhoneCas;

  /// A random id made at each sign-in. When it changes, somebody signed in
  /// again: ask LibreChat who, before showing what this app has stored.
  final String loginId;

  /// LibreChat's renewal cookie, which its pictures need. Only the Kevin app
  /// gets it. It must never renew with it, or the lender is signed out.
  final String? pictureKey;
}

/// What another app said when asked for its login.
class BorrowAnswer {
  const BorrowAnswer.lent(LentLogin this.login) : status = BorrowStatus.lent;
  const BorrowAnswer.signedOut() : status = BorrowStatus.signedOut, login = null;
  const BorrowAnswer.notHome() : status = BorrowStatus.notHome, login = null;
  const BorrowAnswer.tryAgain() : status = BorrowStatus.tryAgain, login = null;

  final BorrowStatus status;

  /// Null unless [status] is [BorrowStatus.lent].
  final LentLogin? login;
}

/// How this app answers the other Kevin apps.
class LoginLender {
  const LoginLender({required this.lend, required this.countWaitingChanges, required this.signOut});

  /// Lends this app's own login. A borrowed login or the demo is never lent:
  /// answer signedOut. [refusedToken] was refused by a service, so renew when
  /// it is still the current one.
  final Future<BorrowAnswer> Function(String? refusedToken) lend;

  /// How many changes would be lost by signing out now.
  final Future<int> Function() countWaitingChanges;

  /// Signs out this app only, and deletes what it stored. Don't borrow again
  /// until the person opens the app: another app may still be signing out.
  final Future<void> Function() signOut;
}

class SharedLogin {
  /// The app that lent last. It is asked first.
  String? _lender;

  /// Answers the other apps from now on. Call it at each start of the app,
  /// also when Android starts it without a screen.
  Future<void> startLending(LoginLender lender) async {
    _channel.setMethodCallHandler((call) => _answer(lender, call));
    await _channel.invokeMethod<void>('startLending');
  }

  /// Asks the other apps for a login. Pass the token that a service refused, to
  /// get a new one.
  Future<BorrowAnswer> borrow({String? refusedToken}) async {
    final lender = _lender;
    if (lender != null) {
      final answer = await _borrowFrom(lender, refusedToken);
      // While it can't lend, another app could hold somebody else's login.
      if (answer.status != BorrowStatus.signedOut) return answer;
      _lender = null;
    }

    var problem = const BorrowAnswer.signedOut();
    for (final app in kevinApps) {
      final answer = await _borrowFrom(app, refusedToken);
      if (answer.status == BorrowStatus.lent) {
        _lender = app;
        return answer;
      }
      if (problem.status == BorrowStatus.signedOut) problem = answer;
    }
    return problem;
  }

  /// How many changes the other apps would lose by signing out now. An app
  /// that gives no readable answer counts as none.
  Future<int> countOtherWaitingChanges() async {
    var total = 0;
    for (final app in kevinApps) {
      try {
        final answer = await _ask(app, 'waitingChanges');
        final count = answer?['count'];
        if (count is int) total += count;
      } on PlatformException {
        continue;
      }
    }
    return total;
  }

  /// Signs out the other apps. Sign out this one first. Returns the apps that
  /// gave no answer, and may still be signed in.
  Future<List<String>> signOutOthers() async {
    final stillSignedIn = <String>[];
    for (final app in kevinApps) {
      try {
        await _ask(app, 'signOut');
      } on PlatformException {
        stillSignedIn.add(app);
      }
    }
    _lender = null;
    return stillSignedIn;
  }

  Future<BorrowAnswer> _borrowFrom(String app, String? refusedToken) async {
    try {
      final answer = await _ask(app, 'borrow', refusedToken: refusedToken);
      if (answer == null) return const BorrowAnswer.signedOut();
      return _readBorrowAnswer(answer);
    } on PlatformException {
      return const BorrowAnswer.tryAgain();
    }
  }

  /// Null when [app] isn't installed or can't share a login. Throws a
  /// PlatformException when it is there but gives no readable answer.
  Future<Map<String, Object?>?> _ask(String app, String question, {String? refusedToken}) async {
    final arguments = {'app': app, 'question': question, 'refusedToken': refusedToken};
    final answer = await _channel
        .invokeMethod<String>('ask', arguments)
        .timeout(_longestWait, onTimeout: () => throw PlatformException(code: 'no_answer'));
    if (answer == null) return null;
    return _readJson(answer);
  }
}

/// The other app can have another version of this plugin, so its answer may be
/// anything.
Map<String, Object?> _readJson(String answer) {
  try {
    final json = jsonDecode(answer);
    if (json is Map<String, Object?>) return json;
  } on FormatException {
    // Reported below, like JSON that is not a map.
  }
  throw PlatformException(code: 'unreadable_answer');
}

/// Answers one question from another app, as JSON. [LoginProvider] has already
/// checked who is asking.
Future<String> _answer(LoginLender lender, MethodCall call) async {
  final arguments = call.arguments as Map<Object?, Object?>;
  switch (arguments['question']) {
    case 'borrow':
      final answer = await lender.lend(arguments['refusedToken'] as String?);
      return jsonEncode(_writeBorrowAnswer(answer, caller: arguments['caller'] as String));
    case 'waitingChanges':
      return jsonEncode({'count': await lender.countWaitingChanges()});
    case 'signOut':
      await lender.signOut();
      return jsonEncode({'signedOut': true});
  }
  throw MissingPluginException();
}

Map<String, Object?> _writeBorrowAnswer(BorrowAnswer answer, {required String caller}) {
  final json = <String, Object?>{'status': answer.status.name};
  final login = answer.login;
  if (login == null) return json;
  json['accessToken'] = login.accessToken;
  json['kevinAddress'] = login.kevinAddress;
  json['trustsPhoneCas'] = login.trustsPhoneCas;
  json['loginId'] = login.loginId;
  if (caller == _kevinApp) json['pictureKey'] = login.pictureKey;
  return json;
}

BorrowAnswer _readBorrowAnswer(Map<String, Object?> json) {
  switch (json['status']) {
    case 'lent':
      return _readLentLogin(json);
    case 'signedOut':
      return const BorrowAnswer.signedOut();
    case 'notHome':
      return const BorrowAnswer.notHome();
  }
  // Also for a word that only a newer version of the other app knows.
  return const BorrowAnswer.tryAgain();
}

/// Answers tryAgain when a field is missing or of another type.
BorrowAnswer _readLentLogin(Map<String, Object?> json) {
  final accessToken = json['accessToken'];
  final kevinAddress = json['kevinAddress'];
  final trustsPhoneCas = json['trustsPhoneCas'];
  final loginId = json['loginId'];
  final pictureKey = json['pictureKey'];
  if (accessToken is! String) return const BorrowAnswer.tryAgain();
  if (kevinAddress is! String) return const BorrowAnswer.tryAgain();
  if (trustsPhoneCas is! bool) return const BorrowAnswer.tryAgain();
  if (loginId is! String) return const BorrowAnswer.tryAgain();
  if (pictureKey is! String?) return const BorrowAnswer.tryAgain();
  return BorrowAnswer.lent(
    LentLogin(
      accessToken: accessToken,
      kevinAddress: kevinAddress,
      trustsPhoneCas: trustsPhoneCas,
      loginId: loginId,
      pictureKey: pictureKey,
    ),
  );
}
