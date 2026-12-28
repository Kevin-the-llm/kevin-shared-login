// Finds the person's login: this app's own, or that of another Kevin app on the
// phone.
//
// Android: the person types Kevin's address, and Kevin's server lists where the
// app's service is. Web: the page comes from the app's own host.
import 'package:flutter/foundation.dart';
import 'package:kevin_shared_login/kevin_shared_login.dart';

import 'addresses.dart';
import 'android_phone.dart';
import 'borrowed_login.dart';
import 'home_http.dart';
import 'kevin_login.dart';
import 'kevin_session.dart';
import 'login.dart';
import 'secret_store.dart';
import 'server_cas.dart';
import 'sign_in_settings.dart';

/// What came of asking the other Kevin apps for a login.
enum BorrowResult {
  borrowed,

  /// No other app has a login to lend.
  nothing,

  /// Another app has one, but home can't be reached to use it.
  notHome,

  /// The app's service doesn't let that person in.
  notAllowed,

  /// Kevin's server doesn't list the app's service, like before it is turned on.
  noService,
}

/// Kevin's server answered, and has no service for the app.
class ServiceMissing extends SignInFailed {
  const ServiceMissing(super.message);
}

class KevinAccount {
  KevinAccount({
    required this.settings,
    required this.http,
    required this.store,
    this.cas = const ServerCas(),
    this.sharedLogin,
  });

  final SignInSettings settings;

  /// Made again when the person changes which CAs to trust.
  HomeHttp http;
  final SecretStore store;

  /// What the connection to home trusts.
  ServerCas cas;

  /// The line to the other Kevin apps on the phone. Null on the web.
  final SharedLogin? sharedLogin;

  /// The person's session, or null when nobody is signed in.
  KevinSession? session;

  static const _kevinAddressKey = 'kevin.address';
  static const _serviceAddressKey = 'service.address';

  /// Makes the connection for this device, and goes on with the login from the
  /// last time.
  static Future<KevinAccount> start(SignInSettings settings) async {
    final account = KevinAccount(
      settings: settings,
      http: HomeHttp.create(),
      store: onAndroid ? const VaultSecretStore() : MemorySecretStore(),
      sharedLogin: onAndroid ? SharedLogin() : null,
    );
    if (onAndroid) account._trust(await readPhoneCas());
    if (kIsWeb) {
      await account.useBrowserLogin();
    } else {
      await account.useKeptLogin();
    }
    return account;
  }

  /// Signed out, with nothing kept and no other Kevin apps.
  factory KevinAccount.inMemory(SignInSettings settings) =>
      KevinAccount(settings: settings, http: HomeHttp.create(), store: MemorySecretStore());

  /// The browser's cookie can't be read, so one renewal has to tell whether it
  /// still counts.
  @visibleForTesting
  Future<void> useBrowserLogin() async {
    final browserSession = _makeOwnSession(_webKevinAddress, _webServiceAddress);
    try {
      await browserSession.login.renew();
      session = browserSession;
    } on Exception {
      session = null;
    }
  }

  /// Away from home the phone keeps its login, and renews it when home is back.
  @visibleForTesting
  Future<void> useKeptLogin() async {
    final kevinAddress = await store.read(_kevinAddressKey);
    final serviceAddress = await store.read(_serviceAddressKey);
    if (kevinAddress == null) return;
    // An update gave the app a service, which only a new sign-in finds.
    if (settings.serviceName != null && serviceAddress == null) return;

    final ownSession = _makeOwnSession(kevinAddress, serviceAddress);
    if (await ownSession.login.hasLogin()) {
      session = ownSession;
      return;
    }
    final otherApps = sharedLogin;
    if (otherApps == null) return;
    final borrowedLogin = BorrowedLogin(sharedLogin: otherApps, store: store);
    if (await borrowedLogin.hasLogin()) {
      session = _makeSession(borrowedLogin, kevinAddress, serviceAddress);
    }
  }

  String get _webKevinAddress => '${Uri.base.origin}/kevin';

  String? get _webServiceAddress => settings.serviceName == null ? null : Uri.base.origin;

  KevinSession _makeOwnSession(String kevinAddress, String? serviceAddress) {
    final login = KevinLogin(http: http, authBase: kevinAddress, store: store);
    return _makeSession(login, kevinAddress, serviceAddress);
  }

  KevinSession _makeSession(Login login, String kevinAddress, String? serviceAddress) =>
      KevinSession(
        http: http,
        login: login,
        kevinAddress: kevinAddress,
        serviceAddress: serviceAddress,
      );

  /// Signs in. [typedAddress] is not used on the web. Throws [SignInFailed],
  /// [NotHome], or a FormatException for a bad address.
  Future<void> signIn(String typedAddress, String email, String password) async {
    final String kevinAddress;
    final String? serviceAddress;
    if (http.platformCookies) {
      kevinAddress = _webKevinAddress;
      serviceAddress = _webServiceAddress;
    } else {
      kevinAddress = cleanKevinAddress(typedAddress);
      serviceAddress = await _findService(kevinAddress);
    }
    await _keepAddresses(kevinAddress, serviceAddress);
    final login = KevinLogin(http: http, authBase: kevinAddress, store: store);
    await login.signIn(email, password);
    final newSession = _makeSession(login, kevinAddress, serviceAddress);
    try {
      await settings.checkAccess?.call(newSession);
      await _open(newSession, email);
    } on Exception catch (problem) {
      // A login that is left here would open the app at the next start.
      await login.signOut();
      if (problem is! SignInAgain) rethrow;
      // The password was right, but the app's service refuses the person.
      throw SignInFailed("This account can't use ${settings.appName}.");
    }
  }

  /// Before the login is kept, so that it never goes to an older address.
  Future<void> _keepAddresses(String kevinAddress, String? serviceAddress) async {
    await store.write(_kevinAddressKey, kevinAddress);
    await store.write(_serviceAddressKey, serviceAddress);
  }

  Future<void> _open(KevinSession newSession, String email) async {
    await settings.prepareFor?.call(email.trim().toLowerCase());
    session = newSession;
  }

  /// Asks the other Kevin apps on this phone for their login, and uses it.
  Future<BorrowResult> borrowLogin() async {
    final otherApps = sharedLogin;
    if (otherApps == null) return BorrowResult.nothing;
    final answer = await otherApps.borrow();
    if (answer.status == BorrowStatus.notHome) return BorrowResult.notHome;
    final lent = answer.login;
    if (lent == null) return BorrowResult.nothing;
    try {
      await _useLentLogin(otherApps, lent);
      return BorrowResult.borrowed;
    } on NotHome {
      return BorrowResult.notHome;
    } on SignInAgain {
      return BorrowResult.notAllowed;
    } on ServiceMissing {
      return BorrowResult.noService;
    } on Exception {
      return BorrowResult.nothing;
    }
  }

  Future<void> _useLentLogin(SharedLogin otherApps, LentLogin lent) async {
    // The person said yes to these certificates in the other app.
    if (lent.trustsPhoneCas && !cas.usesPhoneCas) await usePhoneCas(true);
    final serviceAddress = await _findService(lent.kevinAddress);
    await _keepAddresses(lent.kevinAddress, serviceAddress);
    final login = BorrowedLogin(sharedLogin: otherApps, store: store);
    await login.keep(lent);
    try {
      final newSession = _makeSession(login, lent.kevinAddress, serviceAddress);
      final owner = await newSession.askOwner();
      await settings.checkAccess?.call(newSession);
      await _open(newSession, owner);
    } on Exception {
      await login.forget();
      rethrow;
    }
  }

  /// Lends this app's own login to another Kevin app. A borrowed one is not lent
  /// on: the app that it comes from answers for itself.
  Future<BorrowAnswer> lendLogin(String? refusedToken) async {
    final login = session?.login;
    if (login is! KevinLogin || !await login.hasLogin()) return const BorrowAnswer.signedOut();
    if (refusedToken != null) login.dropOldToken(refusedToken);
    try {
      return BorrowAnswer.lent(
        LentLogin(
          accessToken: await login.token(),
          kevinAddress: login.authBase,
          trustsPhoneCas: cas.usesPhoneCas,
          loginId: await login.loginId(),
          pictureKey: await login.renewalKey(),
        ),
      );
    } on SignInAgain {
      return const BorrowAnswer.signedOut();
    } on NotHome {
      return const BorrowAnswer.notHome();
    }
  }

  /// Asks Kevin's server where the app's service is. Null when the app has none.
  Future<String?> _findService(String kevinAddress) async {
    if (!isSafeServerAddress(kevinAddress)) throw const FormatException('Not a server address');
    final serviceName = settings.serviceName;
    if (serviceName == null) return null;
    final response = await http.send('GET', Uri.parse('$kevinAddress$serverListPath'));
    final problem = 'This Kevin server has no service for ${settings.appName}.';
    if (response.status != 200) throw SignInFailed(problem);
    if (isServiceUnlisted(response.body, serviceName)) throw ServiceMissing(problem);
    final serviceAddress = listedServiceAddress(response.body, serviceName);
    if (serviceAddress == null) throw SignInFailed(problem);
    return serviceAddress;
  }

  /// Signs out this app, and deletes what the device kept.
  Future<void> signOut() async {
    await settings.deleteKept();
    await session?.login.signOut();
    session = null;
  }

  /// Trusts the CA certificates installed on the phone, or stops. The next
  /// sign-in connects with the new trust. Throws [PhoneCasRefused], with the
  /// switch off again, when one of them can't be used.
  Future<ServerCas> usePhoneCas(bool on) async {
    final wasTrusted = _trust(await setPhoneCas(on));
    if (!wasTrusted) {
      await setPhoneCas(false);
      throw const PhoneCasRefused();
    }
    return cas;
  }

  /// Makes a connection that trusts [newCas]. Returns false, and falls back to
  /// the public CAs, when Dart's TLS refuses one of the certificates.
  bool _trust(ServerCas newCas) {
    try {
      http = HomeHttp.create(trustedCaPem: newCas.trustedPem());
      cas = newCas;
      return true;
    } on Exception {
      http = HomeHttp.create();
      cas = const ServerCas();
      return false;
    }
  }
}
