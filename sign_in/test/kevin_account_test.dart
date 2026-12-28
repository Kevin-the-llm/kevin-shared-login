import 'package:flutter_test/flutter_test.dart';
import 'package:kevin_shared_login/kevin_shared_login.dart';
import 'package:kevin_sign_in/src/home_http.dart';
import 'package:kevin_sign_in/src/kevin_account.dart';
import 'package:kevin_sign_in/src/kevin_login.dart';
import 'package:kevin_sign_in/src/secret_store.dart';
import 'package:kevin_sign_in/src/sign_in_settings.dart';

import 'other_apps.dart';
import 'scripted_http.dart';

const _serverList = '{"calendar": "https://calendar.example.com"}';
const _user = '{"email": "Alex@example.com"}';

void main() {
  late ScriptedHttp http;
  late MemorySecretStore store;
  late FakeOtherApps otherApps;
  late List<String> owners;
  late KevinAccount account;

  KevinAccount makeAccount({
    String? serviceName = 'calendar',
    Future<void> Function(String owner)? prepareFor,
  }) => KevinAccount(
    settings: SignInSettings(
      appName: 'Kevin Calendar',
      serviceName: serviceName,
      checkAccess: serviceName == null ? null : (session) => session.send('GET', '/v1/me'),
      prepareFor: prepareFor ?? (owner) async => owners.add(owner),
    ),
    http: http,
    store: store,
    sharedLogin: otherApps,
  );

  setUp(() {
    http = ScriptedHttp();
    store = MemorySecretStore();
    otherApps = FakeOtherApps();
    owners = [];
    account = makeAccount();
  });

  Future<void> signIn() async {
    http.answer(200, _serverList);
    http.answer(200, '{"token": "own-token"}', cookies: {'refreshToken': 'first-key'});
    http.answer(200, '{}');
    await account.signIn('kevin.example.com', 'Alex@example.com ', 'secret');
  }

  Future<void> borrow() async {
    otherApps.answer = BorrowAnswer.lent(lentLogin());
    http.answer(200, _serverList);
    http.answer(200, _user);
    http.answer(200, '{}');
    expect(await account.borrowLogin(), BorrowResult.borrowed);
  }

  group('signing in', () {
    test('finds the service and prepares for the person', () async {
      await signIn();

      expect(http.sentPaths, ['/.well-known/kevin', '/api/auth/login', '/v1/me']);
      expect(http.sent.last.headers['Authorization'], 'Bearer own-token');
      expect(owners, ['alex@example.com']);
      expect(account.session, isNotNull);
    });

    test('an account that the service refuses is signed out again', () async {
      http.answer(200, _serverList);
      http.answer(200, '{"token": "own-token"}', cookies: {'refreshToken': 'first-key'});
      http.answer(401, '');
      http.answer(200, '{"token": "new-token"}', cookies: {'refreshToken': 'second-key'});
      http.answer(401, '');

      await expectLater(
        account.signIn('kevin.example.com', 'alex@example.com', 'secret'),
        throwsA(isA<SignInFailed>()),
      );
      expect(account.session, isNull);
      expect(await store.read('kevin.refresh'), isNull);
      expect(owners, isEmpty);
    });

    test('keeps no login when the old data could not be deleted', () async {
      account = makeAccount(prepareFor: (owner) async => throw Exception('The disk is full'));

      final signingIn = signIn();
      // For the logout.
      http.answer(200, '');
      await expectLater(signingIn, throwsException);
      account = makeAccount();
      await account.useKeptLogin();

      expect(account.session, isNull);
    });

    test('an app without a service needs only the login', () async {
      account = makeAccount(serviceName: null);
      http.answer(200, '{"token": "own-token"}', cookies: {'refreshToken': 'first-key'});

      await account.signIn('kevin.example.com', 'alex@example.com', 'secret');

      expect(http.sentPaths, ['/api/auth/login']);
      expect(account.session!.serviceAddress, isNull);
    });

    test('a bad address gets no password', () async {
      await expectLater(
        account.signIn('https://kevin.example.com@other.example', 'alex@example.com', 'secret'),
        throwsA(isA<FormatException>()),
      );
      expect(http.sent, isEmpty);
    });
  });

  group('the next start', () {
    test('goes on with the own login', () async {
      await signIn();
      account = makeAccount();
      await account.useKeptLogin();

      expect(account.session!.login, isA<KevinLogin>());
      expect(account.session!.serviceAddress, 'https://calendar.example.com');
    });

    test('goes on with a borrowed login', () async {
      await borrow();
      account = makeAccount();
      await account.useKeptLogin();

      expect(await account.session!.login.token(), 'lent-token');
    });

    test('is signed out after a sign-out', () async {
      await signIn();
      http.answer(200, '');
      await account.signOut();
      account = makeAccount();
      await account.useKeptLogin();

      expect(account.session, isNull);
    });
  });

  group('borrowing', () {
    test('uses the login of another app', () async {
      await borrow();

      expect(http.sentPaths, ['/.well-known/kevin', '/api/user', '/v1/me']);
      expect(http.sent.last.headers['Authorization'], 'Bearer lent-token');
      expect(owners, ['alex@example.com']);
    });

    test('asks for a new token when the lent one has expired', () async {
      otherApps.answer = BorrowAnswer.lent(lentLogin());
      http.answer(200, _serverList);
      http.answer(401, '');
      http.answer(200, _user);
      http.answer(200, '{}');

      expect(await account.borrowLogin(), BorrowResult.borrowed);
      expect(otherApps.refusedTokens, [null, 'lent-token']);
    });

    test('says so when the service does not let the person in', () async {
      otherApps.answer = BorrowAnswer.lent(lentLogin());
      http.answer(200, _serverList);
      http.answer(200, _user);
      http.answer(401, '');
      http.answer(401, '');

      expect(await account.borrowLogin(), BorrowResult.notAllowed);
      expect(account.session, isNull);
      expect(owners, isEmpty);
    });

    test('says so when the server does not have the service', () async {
      otherApps.answer = BorrowAnswer.lent(lentLogin());
      http.answer(200, '{}');
      expect(await account.borrowLogin(), BorrowResult.noService);
      expect(account.session, isNull);

      // None of these says that the service is not there.
      const unsafeList = '{"calendar": "http://calendar.example.com"}';
      for (final (status, body) in [(502, '{}'), (200, '<html>'), (200, unsafeList)]) {
        http.answer(status, body);
        expect(await account.borrowLogin(), BorrowResult.nothing, reason: '$status $body');
      }
    });

    test('says so away from home', () async {
      otherApps.answer = BorrowAnswer.lent(lentLogin());
      http.fail(const NotHome());
      expect(await account.borrowLogin(), BorrowResult.notHome);

      otherApps.answer = const BorrowAnswer.notHome();
      expect(await account.borrowLogin(), BorrowResult.notHome);
    });

    test('a borrowed login is not lent on', () async {
      await borrow();

      expect((await account.lendLogin(null)).status, BorrowStatus.signedOut);
    });
  });

  group('lending', () {
    test('lends nothing when signed out', () async {
      expect((await account.lendLogin(null)).status, BorrowStatus.signedOut);
    });

    test('lends the own login, always with the same id', () async {
      await signIn();

      final lent = (await account.lendLogin(null)).login!;
      final lentAgain = (await account.lendLogin(null)).login!;

      expect(lent.accessToken, 'own-token');
      expect(lent.kevinAddress, 'https://kevin.example.com');
      expect(lent.pictureKey, 'first-key');
      expect(lentAgain.loginId, lent.loginId);
    });

    test('renews only for a token that is still the current one', () async {
      await signIn();
      http.answer(200, '{"token": "new-token"}', cookies: {'refreshToken': 'second-key'});

      final afterRefusal = await account.lendLogin('own-token');
      final afterOldRefusal = await account.lendLogin('own-token');

      expect(afterRefusal.login!.accessToken, 'new-token');
      expect(afterOldRefusal.login!.accessToken, 'new-token');
      expect(http.sentPaths.where((path) => path == '/api/auth/refresh'), hasLength(1));
    });

    test('a new sign-in has a new id', () async {
      await signIn();
      final firstId = (await account.lendLogin(null)).login!.loginId;
      await signIn();

      expect((await account.lendLogin(null)).login!.loginId, isNot(firstId));
    });
  });
}
