import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin_sign_in/src/home_http.dart';
import 'package:kevin_sign_in/src/kevin_session.dart';
import 'package:kevin_sign_in/src/login.dart';

import 'scripted_http.dart';

/// A login whose tokens are "token-1", "token-2" and so on.
class _FakeLogin implements Login {
  int _tokenNumber = 1;
  final droppedTokens = <String>[];
  bool forgotten = false;

  @override
  Future<String> token() async => 'token-$_tokenNumber';

  @override
  void dropToken(String refusedToken) => droppedTokens.add(refusedToken);

  @override
  Future<String> renew() async {
    _tokenNumber++;
    return token();
  }

  @override
  Future<void> forget() async => forgotten = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late ScriptedHttp http;
  late _FakeLogin login;
  late KevinSession session;
  late int timesEnded;
  late int timesClosed;

  KevinSession makeSession({String? serviceAddress = 'https://tasks.example.com'}) => KevinSession(
    http: http,
    login: login,
    kevinAddress: 'https://kevin.example.com',
    serviceAddress: serviceAddress,
  )..onEnded = () => timesEnded++;

  void answerStream(int status, [List<String> lines = const []]) {
    http.answerStream(HomeStream(status, Stream.fromIterable(lines), () => timesClosed++));
  }

  List<String?> sentTokens() => [for (final request in http.sent) request.headers['Authorization']];

  setUp(() {
    http = ScriptedHttp();
    login = _FakeLogin();
    timesEnded = 0;
    timesClosed = 0;
    session = makeSession();
  });

  group('openStream', () {
    test('opens the stream with the login and the headers of the app', () async {
      answerStream(200, ['id: 5', 'data: {}']);

      final stream = await session.openStream('/v1/live', headers: {'Last-Event-ID': '4'});

      expect(await stream.lines.toList(), ['id: 5', 'data: {}']);
      final request = http.sent.single;
      expect(request.url, Uri.parse('https://tasks.example.com/v1/live'));
      expect(request.headers, {
        'Accept': 'text/event-stream',
        'Last-Event-ID': '4',
        'Authorization': 'Bearer token-1',
      });
      expect(timesClosed, 0);
    });

    test('renews a refused token and opens the stream again', () async {
      answerStream(401);
      answerStream(200, ['data: {}']);

      final stream = await session.openStream('/v1/live');

      expect(await stream.lines.toList(), ['data: {}']);
      expect(sentTokens(), ['Bearer token-1', 'Bearer token-2']);
      expect(login.droppedTokens, ['token-1']);
      expect(timesClosed, 1);
      expect(timesEnded, 0);
    });

    test('ends the login when the new token is refused too', () async {
      answerStream(401);
      answerStream(401);

      await expectLater(session.openStream('/v1/live'), throwsA(isA<SignInAgain>()));

      expect(login.forgotten, isTrue);
      expect(timesClosed, 2);
      expect(timesEnded, 1);
    });

    test('closes the stream and keeps the login when the service has trouble', () async {
      answerStream(503);

      await expectLater(session.openStream('/v1/live'), throwsA(isA<NotHome>()));

      expect(timesClosed, 1);
      expect(login.forgotten, isFalse);
      expect(timesEnded, 0);
    });

    test('needs an app that has a service', () async {
      session = makeSession(serviceAddress: null);

      await expectLater(session.openStream('/v1/live'), throwsStateError);
      expect(http.sent, isEmpty);
    });
  });

  group('makeHomeStream', () {
    test('an answer that stays open comes in lines', () async {
      final bytes = Stream.fromIterable(['id: 5\nda'.codeUnits, 'ta: {}\n\n'.codeUnits]);
      final stream = makeHomeStream(200, bytes, onClose: () {});

      expect(await stream.lines.toList(), ['id: 5', 'data: {}', '']);
    });

    test('closing ends the lines while a reader waits', () async {
      final bytes = StreamController<List<int>>();
      final stream = makeHomeStream(200, bytes.stream, onClose: () => timesClosed++);
      final lines = stream.lines.toList();

      stream.close();

      expect(await lines, isEmpty);
      expect(timesClosed, 1);
    });

    test('closing is quiet when the waiting read then fails', () async {
      final read = Completer<List<int>>();
      Stream<List<int>> readBytes() async* {
        yield await read.future;
      }

      // On the web, closing aborts the read that waits.
      final stream = makeHomeStream(
        200,
        readBytes(),
        onClose: () => read.completeError(Exception('Aborted')),
      );
      final lines = stream.lines.toList();
      await pumpEventQueue();

      stream.close();
      await pumpEventQueue();

      expect(await lines, isEmpty);
    });

    test('a lost connection gives an error and ends the lines', () async {
      final bytes = Stream<List<int>>.error(Exception('Connection lost'));
      final stream = makeHomeStream(200, bytes, onClose: () {});

      await expectLater(stream.lines, emitsInOrder([emitsError(isA<NotHome>()), emitsDone]));
    });
  });
}
