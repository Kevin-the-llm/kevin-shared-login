import 'package:flutter_test/flutter_test.dart';
import 'package:kevin_shared_login/kevin_shared_login.dart';
import 'package:kevin_sign_in/kevin_sign_in.dart';
import 'package:kevin_sign_in/src/kevin_account.dart';
import 'package:kevin_sign_in/src/secret_store.dart';
import 'package:kevin_sign_in/src/sign_in_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'other_apps.dart';
import 'scripted_http.dart';

/// Opens the app as a phone does: it is on the screen a moment after it started.
Future<void> _openOnPhone(WidgetTester tester, KevinSignIn signIn) async {
  await tester.pumpWidget(_TestApp(signIn));
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpAndSettle();
}

class _TestApp extends StatelessWidget {
  const _TestApp(this.signIn);

  final KevinSignIn signIn;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: SignInGate(
      signIn: signIn,
      buildApp: (context, session) => _FirstScreen('The app', signIn),
      buildDemo: (context) => _FirstScreen('The demo', signIn),
    ),
  );
}

class _FirstScreen extends StatelessWidget {
  const _FirstScreen(this.words, this.signIn);

  final String words;
  final KevinSignIn signIn;

  void _openSecondScreen(BuildContext context) {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (context) => _SecondScreen(signIn)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: TextButton(onPressed: () => _openSecondScreen(context), child: Text(words)),
  );
}

class _SecondScreen extends StatelessWidget {
  const _SecondScreen(this.signIn);

  final KevinSignIn signIn;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: TextButton(onPressed: () => askToSignOut(context, signIn), child: const Text('Leave')),
  );
}

void main() {
  late ScriptedHttp http;
  late FakeOtherApps otherApps;
  late int waitingChanges;

  setUp(() {
    http = ScriptedHttp();
    otherApps = FakeOtherApps();
    waitingChanges = 0;
  });

  KevinSignIn makeSignIn({String? serviceName}) {
    final settings = SignInSettings(
      appName: 'Kevin Test',
      serviceName: serviceName,
      countWaitingChanges: () async => waitingChanges,
    );
    final account = KevinAccount(
      settings: settings,
      http: http,
      store: MemorySecretStore(),
      sharedLogin: otherApps,
    );
    final signIn = KevinSignIn(account);
    addTearDown(signIn.dispose);
    return signIn;
  }

  void letBorrow() {
    otherApps.answer = BorrowAnswer.lent(lentLogin());
    http.answer(200, '{"email": "alex@example.com"}');
  }

  Future<void> tapWords(WidgetTester tester, String words) async {
    await tester.tap(find.text(words));
    await tester.pumpAndSettle();
  }

  testWidgets('signs in with the typed address, login and password', (tester) async {
    await _openOnPhone(tester, makeSignIn());
    http.answer(200, '{"token": "own-token"}', cookies: {'refreshToken': 'first-key'});

    await tester.enterText(find.widgetWithText(TextField, "Kevin's address"), 'kevin.example.com');
    await tester.enterText(find.widgetWithText(TextField, 'Kevin login'), 'alex@example.com');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'secret');
    await tapWords(tester, 'Sign in');

    expect(find.text('The app'), findsOneWidget);
    expect(http.sent.single.url.toString(), 'https://kevin.example.com/api/auth/login');
  });

  testWidgets('an app without other Kevin apps opens on sign-in', (tester) async {
    final signIn = KevinSignIn.inMemory(const SignInSettings(appName: 'Kevin Test'));
    addTearDown(signIn.dispose);
    await _openOnPhone(tester, signIn);

    expect(find.byType(SignInScreen), findsOneWidget);
  });

  testWidgets('says what is missing or wrong', (tester) async {
    await _openOnPhone(tester, makeSignIn());

    await tapWords(tester, 'Sign in');
    expect(find.textContaining("Type Kevin's address"), findsOneWidget);

    http.answer(401, '{}');
    await tester.enterText(find.widgetWithText(TextField, "Kevin's address"), 'kevin.example.com');
    await tester.enterText(find.widgetWithText(TextField, 'Kevin login'), 'alex@example.com');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'wrong');
    await tapWords(tester, 'Sign in');
    expect(find.text('Wrong email or password.'), findsOneWidget);
  });

  testWidgets('opens signed in when another Kevin app has a login', (tester) async {
    letBorrow();
    await _openOnPhone(tester, makeSignIn());

    expect(find.text('The app'), findsOneWidget);

    // Another app tells this one to sign out. It must not borrow again.
    await otherApps.lender.signOut();
    await tester.pumpAndSettle();
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(otherApps.refusedTokens, hasLength(1));
  });

  testWidgets('does not borrow during a sign-in', (tester) async {
    final signIn = makeSignIn();
    await _openOnPhone(tester, signIn);
    http.answer(200, '{"token": "own-token"}', cookies: {'refreshToken': 'first-key'});

    final signingIn = signIn.signIn('kevin.example.com', 'alex@example.com', 'secret');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await signingIn;

    expect(otherApps.refusedTokens, hasLength(1));
  });

  testWidgets('does not borrow without a screen', (tester) async {
    tester.binding.resetInternalState();
    letBorrow();
    makeSignIn();
    await tester.pump();

    expect(otherApps.refusedTokens, isEmpty);
  });

  testWidgets('says why the login of another app can not be used', (tester) async {
    otherApps.answer = const BorrowAnswer.notHome();
    await _openOnPhone(tester, makeSignIn());

    expect(find.textContaining('signed in to another Kevin app'), findsOneWidget);
  });

  testWidgets('says that the server does not have the app yet, until it does', (tester) async {
    otherApps.answer = BorrowAnswer.lent(lentLogin());
    http.answer(200, '{}');
    await _openOnPhone(tester, makeSignIn(serviceName: 'test'));
    expect(find.textContaining("doesn't have Kevin Test yet"), findsOneWidget);

    http.answer(200, '{"test": "https://test.example.com"}');
    http.answer(200, '{"email": "alex@example.com"}');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('The app'), findsOneWidget);
  });

  testWidgets('signing out closes the open screens and signs out the other apps', (tester) async {
    letBorrow();
    await _openOnPhone(tester, makeSignIn());
    await tapWords(tester, 'The app');
    await tapWords(tester, 'Leave');

    expect(find.byType(SignInScreen), findsOneWidget);
    expect(otherApps.areSignedOut, isTrue);
  });

  testWidgets('asks before a sign-out that loses changes', (tester) async {
    waitingChanges = 1;
    otherApps.waitingChanges = 1;
    letBorrow();
    await _openOnPhone(tester, makeSignIn());
    await tapWords(tester, 'The app');
    await tapWords(tester, 'Leave');

    expect(find.textContaining('2 changes were not sent home'), findsOneWidget);
    await tapWords(tester, 'Stay signed in');
    expect(otherApps.areSignedOut, isFalse);

    await tapWords(tester, 'Leave');
    await tapWords(tester, 'Sign out');
    expect(find.byType(SignInScreen), findsOneWidget);
  });

  testWidgets('goes back to sign-in when the login has ended', (tester) async {
    letBorrow();
    final signIn = makeSignIn();
    await _openOnPhone(tester, signIn);
    await tapWords(tester, 'The app');

    otherApps.answer = const BorrowAnswer.signedOut();
    final oldSession = signIn.session!;
    oldSession.onEnded!();
    await tester.pumpAndSettle();

    expect(find.byType(SignInScreen), findsOneWidget);

    // A late failure of the old session must not end the new one.
    http.answer(200, '{"token": "own-token"}', cookies: {'refreshToken': 'first-key'});
    await signIn.signIn('kevin.example.com', 'alex@example.com', 'secret');
    oldSession.onEnded!();
    await tester.pumpAndSettle();
    expect(find.text('The app'), findsOneWidget);
  });

  testWidgets('the demo neither lends nor signs out the other apps', (tester) async {
    await _openOnPhone(tester, makeSignIn());
    await tapWords(tester, 'No server yet? Try the demo');

    expect(find.text('The demo'), findsOneWidget);
    expect((await otherApps.lender.lend(null)).status, BorrowStatus.signedOut);

    await tapWords(tester, 'The demo');
    await tapWords(tester, 'Leave');
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(otherApps.areSignedOut, isFalse);
  });
}
