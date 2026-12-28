import 'dart:convert';

import 'home_http.dart';
import 'login.dart';

/// The calls that a signed-in app makes.
class KevinSession {
  KevinSession({
    required this.http,
    required this.login,
    required this.kevinAddress,
    required this.serviceAddress,
  });

  final HomeHttp http;
  final Login login;

  /// Kevin's own address, or /kevin on the app's host on the web.
  final String kevinAddress;

  /// Null for an app that has no service of its own.
  final String? serviceAddress;

  /// Told when the login has ended, so that the app goes back to sign-in.
  void Function()? onEnded;

  /// Calls the app's service at [path], like "/v1/me". [body] is sent as JSON.
  /// Throws [NotHome], or [SignInAgain] when the service refuses the login.
  Future<HomeResponse> send(
    String method,
    String path, {
    Object? body,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final address = serviceAddress;
    if (address == null) throw StateError('This app has no serviceName');
    final url = Uri.parse('$address$path');
    final encodedBody = body == null ? null : jsonEncode(body);
    try {
      return await _sendWithLogin(method, url, headers, encodedBody, timeout);
    } on SignInAgain {
      onEnded?.call();
      rethrow;
    }
  }

  /// Opens an answer at [path] that stays open and comes in lines, like the live
  /// changes of the app's service. Close it when the app is done with it.
  /// Throws [NotHome], or [SignInAgain] when the service refuses the login.
  Future<HomeStream> openStream(String path, {Map<String, String> headers = const {}}) async {
    final address = serviceAddress;
    if (address == null) throw StateError('This app has no serviceName');
    try {
      return await _openStreamWithLogin(Uri.parse('$address$path'), headers);
    } on SignInAgain {
      onEnded?.call();
      rethrow;
    }
  }

  /// The email address of the person, from Kevin's server. Not on the web, where
  /// only the sign-in calls reach that server.
  Future<String> askOwner() async {
    const timeout = Duration(seconds: 30);
    final url = Uri.parse('$kevinAddress/api/user');
    final response = await _sendWithLogin('GET', url, const {}, null, timeout);
    if (response.status != 200) throw const NotHome();
    final Object? user;
    try {
      user = jsonDecode(response.body);
    } on FormatException {
      throw const NotHome();
    }
    if (user is! Map || user['email'] is! String) throw const NotHome();
    return user['email'] as String;
  }

  /// Makes one call. A refused token is renewed once, and the call is made again.
  Future<HomeResponse> _sendWithLogin(
    String method,
    Uri url,
    Map<String, String> headers,
    String? body,
    Duration timeout,
  ) async {
    var token = await login.token();
    var response = await _sendWithToken(token, method, url, headers, body, timeout);
    if (response.status == 401) {
      login.dropToken(token);
      token = await login.renew();
      response = await _sendWithToken(token, method, url, headers, body, timeout);
    }
    if (response.status == 401) {
      // Kevin renews this login, but the service doesn't let the person in.
      await login.forget();
      throw const SignInAgain();
    }
    return response;
  }

  /// Opens one stream. A refused token is renewed once, as in [_sendWithLogin].
  Future<HomeStream> _openStreamWithLogin(Uri url, Map<String, String> headers) async {
    var token = await login.token();
    var stream = await _openStreamWithToken(token, url, headers);
    if (stream.status == 401) {
      stream.close();
      login.dropToken(token);
      token = await login.renew();
      stream = await _openStreamWithToken(token, url, headers);
    }
    if (stream.status == 200) return stream;
    stream.close();
    if (stream.status == 401) {
      await login.forget();
      throw const SignInAgain();
    }
    throw const NotHome();
  }

  Future<HomeStream> _openStreamWithToken(String token, Uri url, Map<String, String> headers) {
    final allHeaders = {
      'Accept': 'text/event-stream',
      ...headers,
      'Authorization': 'Bearer $token',
    };
    return http.stream(url, headers: allHeaders);
  }

  Future<HomeResponse> _sendWithToken(
    String token,
    String method,
    Uri url,
    Map<String, String> headers,
    String? body,
    Duration timeout,
  ) {
    final allHeaders = {'Accept': 'application/json', ...headers, 'Authorization': 'Bearer $token'};
    return http.send(method, url, headers: allHeaders, body: body, timeout: timeout);
  }
}
