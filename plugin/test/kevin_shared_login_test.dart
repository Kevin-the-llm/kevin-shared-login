import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin_shared_login/kevin_shared_login.dart';

const channelName = 'io.github.kevin_the_llm/shared_login';
const channel = MethodChannel(channelName);
const kevin = 'io.github.kevin_the_llm.kevin';
const mail = 'io.github.kevin_the_llm.kevinmail';
const calendar = 'io.github.kevin_the_llm.kevincalendar';

const lentLogin = LentLogin(
  accessToken: 'token-1',
  kevinAddress: 'https://kevin.example.com',
  trustsPhoneCas: true,
  loginId: 'login-1',
  pictureKey: 'picture-key',
);

/// Stands in for the other apps. An app that isn't in [answers] isn't installed.
class FakePhone {
  final answers = <String, Map<String, Object?>>{};
  final appsWithoutAnswer = <String>{};
  final appsWithBrokenJson = <String>{};
  final asked = <String>[];

  Future<Object?> handle(MethodCall call) async {
    if (call.method == 'startLending') return null;
    final app = call.arguments['app'] as String;
    asked.add('$app ${call.arguments['question']}');
    if (appsWithoutAnswer.contains(app)) throw PlatformException(code: 'no_answer');
    if (appsWithBrokenJson.contains(app)) return 'not json';
    final answer = answers[app];
    return answer == null ? null : jsonEncode(answer);
  }
}

Map<String, Object?> lent(String accessToken) => {
  'status': 'lent',
  'accessToken': accessToken,
  'kevinAddress': 'https://kevin.example.com',
  'trustsPhoneCas': false,
  'loginId': 'login-1',
};

LoginLender lenderThat({
  Future<BorrowAnswer> Function(String?)? lend,
  Future<void> Function()? signOut,
}) => LoginLender(
  lend: lend ?? (_) async => const BorrowAnswer.lent(lentLogin),
  countWaitingChanges: () async => 3,
  signOut: signOut ?? () async {},
);

/// Asks this app as Android does for another app.
Future<Map<String, Object?>> askThisApp(
  String question, {
  String caller = calendar,
  String? refusedToken,
}) async {
  final call = MethodCall('answer', {
    'question': question,
    'caller': caller,
    'refusedToken': refusedToken,
  });
  ByteData? reply;
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
    channelName,
    channel.codec.encodeMethodCall(call),
    (data) => reply = data,
  );
  return jsonDecode(channel.codec.decodeEnvelope(reply!) as String) as Map<String, Object?>;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakePhone phone;
  late SharedLogin sharedLogin;

  setUp(() {
    phone = FakePhone();
    sharedLogin = SharedLogin();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      phone.handle,
    );
  });

  group('borrow', () {
    test('is signed out when no other app is there', () async {
      final answer = await sharedLogin.borrow();
      expect(answer.status, BorrowStatus.signedOut);
      expect(phone.asked, hasLength(kevinApps.length));
    });

    test('skips a signed-out app and reads the login of the next one', () async {
      phone.answers[kevin] = {'status': 'signedOut'};
      phone.answers[mail] = lent('token-1');
      final answer = await sharedLogin.borrow();
      expect(answer.login!.accessToken, 'token-1');
      expect(answer.login!.kevinAddress, 'https://kevin.example.com');
      expect(answer.login!.loginId, 'login-1');
    });

    test('goes past an app that gives no answer', () async {
      phone.appsWithoutAnswer.add(kevin);
      phone.answers[mail] = lent('token-1');
      expect((await sharedLogin.borrow()).status, BorrowStatus.lent);
    });

    test('says so when the only app with a login is not home', () async {
      phone.answers[kevin] = {'status': 'signedOut'};
      phone.answers[mail] = {'status': 'notHome'};
      expect((await sharedLogin.borrow()).status, BorrowStatus.notHome);
    });

    test('does not move to another login while its lender has trouble', () async {
      phone.answers[mail] = lent('token-1');
      await sharedLogin.borrow();
      phone.appsWithoutAnswer.add(mail);
      phone.answers[kevin] = lent('token-of-somebody-else');
      expect((await sharedLogin.borrow()).status, BorrowStatus.tryAgain);
    });

    test('finds a new lender when the old one signed out', () async {
      phone.answers[mail] = lent('token-1');
      await sharedLogin.borrow();
      phone.answers[mail] = {'status': 'signedOut'};
      phone.answers[calendar] = lent('token-2');
      expect((await sharedLogin.borrow()).login!.accessToken, 'token-2');
    });

    test('tries again later on an answer it does not know', () async {
      phone.answers[mail] = {'status': 'something new'};
      expect((await sharedLogin.borrow()).status, BorrowStatus.tryAgain);
    });
  });

  group('an app with another version of the plugin', () {
    test('does not stop the search when its login lacks a field', () async {
      phone.answers[kevin] = {'status': 'lent', 'accessToken': 'token-1'};
      phone.answers[mail] = lent('token-2');
      expect((await sharedLogin.borrow()).login!.accessToken, 'token-2');
    });

    test('does not stop the search when its answer is not JSON', () async {
      phone.appsWithBrokenJson.add(kevin);
      phone.answers[mail] = lent('token-2');
      expect((await sharedLogin.borrow()).login!.accessToken, 'token-2');
    });

    test('counts as no waiting changes when its count is unreadable', () async {
      phone.appsWithBrokenJson.add(kevin);
      phone.answers[mail] = {'count': 'many'};
      phone.answers[calendar] = {'count': 2};
      expect(await sharedLogin.countOtherWaitingChanges(), 2);
    });

    test('may still be signed in when its answer is unreadable', () async {
      phone.appsWithBrokenJson.add(mail);
      expect(await sharedLogin.signOutOthers(), [mail]);
    });
  });

  group('lending', () {
    test('passes the refused token on, and answers with the login', () async {
      String? refused;
      await sharedLogin.startLending(
        lenderThat(
          lend: (refusedToken) async {
            refused = refusedToken;
            return const BorrowAnswer.lent(lentLogin);
          },
        ),
      );
      final answer = await askThisApp('borrow', refusedToken: 'token-0');
      expect(refused, 'token-0');
      expect(answer['status'], 'lent');
      expect(answer['accessToken'], 'token-1');
      expect(answer['trustsPhoneCas'], true);
    });

    test('gives the picture key to the Kevin app only', () async {
      await sharedLogin.startLending(lenderThat());
      expect((await askThisApp('borrow', caller: kevin))['pictureKey'], 'picture-key');
      expect(await askThisApp('borrow', caller: calendar), isNot(contains('pictureKey')));
    });

    test('a signed-out app lends nothing', () async {
      await sharedLogin.startLending(lenderThat(lend: (_) async => const BorrowAnswer.signedOut()));
      expect(await askThisApp('borrow'), {'status': 'signedOut'});
    });

    test('signs out, and counts waiting changes', () async {
      var signedOut = false;
      await sharedLogin.startLending(lenderThat(signOut: () async => signedOut = true));
      expect(await askThisApp('waitingChanges'), {'count': 3});
      await askThisApp('signOut');
      expect(signedOut, true);
    });
  });

  group('signing out the others', () {
    test('asks every app, and names those that gave no answer', () async {
      phone.answers[mail] = {'signedOut': true};
      phone.appsWithoutAnswer.add(calendar);
      expect(await sharedLogin.signOutOthers(), [calendar]);
      expect(phone.asked, contains('$mail signOut'));
    });

    test('adds up the waiting changes', () async {
      phone.answers[mail] = {'count': 1};
      phone.answers[calendar] = {'count': 2};
      phone.appsWithoutAnswer.add(kevin);
      expect(await sharedLogin.countOtherWaitingChanges(), 3);
    });
  });
}
