// What a call home needs from a login. It is this app's own (KevinLogin), or
// borrowed from another Kevin app on the phone (BorrowedLogin).

/// The login has ended, so the person has to sign in again.
class SignInAgain implements Exception {
  const SignInAgain();
}

abstract class Login {
  /// The token to send with a call. Gets a new one when there is none.
  Future<String> token();

  /// Drops a token that the service refused, so the next call gets a
  /// new one.
  void dropToken(String refusedToken);

  /// Gets a new token. Throws SignInAgain or NotHome.
  Future<String> renew();

  /// True when a login is kept from before. It may still have expired.
  Future<bool> hasLogin();

  /// Signs out this app.
  Future<void> signOut();

  /// Forgets the login on this device.
  Future<void> forget();
}
