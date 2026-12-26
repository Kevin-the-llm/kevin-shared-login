// Two tiny apps from one codebase, for scripts/qa-phone.sh. They have the ids of
// real Kevin apps, because the plugin trusts no others.
//
//  - mail has a made-up login of its own, and lends it.
//  - calendar borrows, and writes each answer to the phone's log.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kevin_shared_login/kevin_shared_login.dart';

final sharedLogin = SharedLogin();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ColoredBox(color: Color(0xFFFFF4E0)));
  if (appFlavor == 'mail') {
    await sharedLogin.startLending(MadeUpLogin().lender);
  } else {
    await borrowAndSignOut();
  }
}

/// A login whose tokens are numbered, so a renewal shows.
class MadeUpLogin {
  bool _isSignedIn = true;
  int _tokenNumber = 1;

  late final lender = LoginLender(
    lend: _lend,
    countWaitingChanges: () async => 0,
    signOut: () async => _isSignedIn = false,
  );

  Future<BorrowAnswer> _lend(String? refusedToken) async {
    if (!_isSignedIn) return const BorrowAnswer.signedOut();
    if (refusedToken == 'token-$_tokenNumber') _tokenNumber++;
    return BorrowAnswer.lent(
      LentLogin(
        accessToken: 'token-$_tokenNumber',
        kevinAddress: 'https://kevin.example.com',
        trustsPhoneCas: false,
        loginId: 'login-1',
      ),
    );
  }
}

/// Borrows, renews, and signs the other app out.
Future<void> borrowAndSignOut() async {
  final first = await sharedLogin.borrow();
  report('first', first);
  final second = await sharedLogin.borrow(refusedToken: first.login?.accessToken);
  report('renewed', second);
  await sharedLogin.signOutOthers();
  report('after sign-out', await sharedLogin.borrow());
}

void report(String step, BorrowAnswer answer) {
  debugPrint('QA $step: ${answer.status.name} ${answer.login?.accessToken ?? ''}'.trim());
}
