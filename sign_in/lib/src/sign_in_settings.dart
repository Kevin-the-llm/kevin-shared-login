import 'kevin_session.dart';

Future<int> _noChanges() async => 0;

Future<void> _nothingKept() async {}

/// What the sign-in has to know about the app.
class SignInSettings {
  const SignInSettings({
    required this.appName,
    this.serviceName,
    this.checkAccess,
    this.prepareFor,
    this.countWaitingChanges = _noChanges,
    this.deleteKept = _nothingKept,
  });

  /// The app's name as the person knows it, like "Kevin Calendar".
  final String appName;

  /// The app's service in the list on Kevin's server, like "calendar". Null for
  /// an app that has no service of its own.
  final String? serviceName;

  /// Makes one call to the service, to see that it lets the person in.
  /// [KevinSession.send] throws SignInAgain when it doesn't.
  final Future<void> Function(KevinSession session)? checkAccess;

  /// Runs before the app opens for somebody who just signed in. [owner] is their
  /// email address. Delete here what the device keeps of anybody else.
  final Future<void> Function(String owner)? prepareFor;

  /// How many changes would be lost by signing out now.
  final Future<int> Function() countWaitingChanges;

  /// Deletes what the device keeps of the person. Runs at each sign-out.
  final Future<void> Function() deleteKept;
}
