import 'package:material_ui/material_ui.dart';

import 'android_phone.dart';
import 'kevin_session.dart';
import 'kevin_sign_in.dart';
import 'sign_in_screen.dart';

/// Shows the sign-in screen until somebody is signed in, and then the app. Make
/// it the `home` of the MaterialApp: a sign-out closes the screens on top of it.
class SignInGate extends StatefulWidget {
  const SignInGate({
    super.key,
    required this.signIn,
    required this.buildApp,
    this.buildDemo,
    this.logo,
  });

  final KevinSignIn signIn;

  /// Makes the app's first screen for the person who is signed in.
  final Widget Function(BuildContext context, KevinSession session) buildApp;

  /// Makes the app's first screen with made-up data. Null offers no demo.
  final WidgetBuilder? buildDemo;

  /// The app's mark, above its name.
  final Widget? logo;

  @override
  State<SignInGate> createState() => _SignInGateState();
}

class _SignInGateState extends State<SignInGate> {
  /// What the screens on top of this one belong to.
  KevinSession? _shownSession;
  bool _showsDemo = false;

  @override
  void initState() {
    super.initState();
    _shownSession = widget.signIn.session;
    widget.signIn.addListener(_update);
  }

  @override
  void dispose() {
    widget.signIn.removeListener(_update);
    super.dispose();
  }

  void _update() {
    final signIn = widget.signIn;
    if (signIn.session != _shownSession || signIn.isDemo != _showsDemo) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    setState(() {
      _shownSession = signIn.session;
      _showsDemo = signIn.isDemo;
    });
  }

  @override
  Widget build(BuildContext context) {
    final signIn = widget.signIn;
    final session = signIn.session;
    final buildDemo = widget.buildDemo;
    if (session != null) {
      // A new login starts the screens over.
      return KeyedSubtree(key: ObjectKey(session), child: widget.buildApp(context, session));
    }
    if (signIn.isDemo && buildDemo != null) return buildDemo(context);
    if (signIn.isFirstLook) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return SignInScreen(
      appName: signIn.appName,
      logo: widget.logo,
      onSignIn: signIn.signIn,
      onDemo: buildDemo == null ? null : signIn.startDemo,
      asksAddress: !signIn.account.http.platformCookies,
      cas: signIn.account.cas,
      onUsePhoneCas: onAndroid ? signIn.usePhoneCas : null,
      borrowProblem: signIn.borrowProblem,
    );
  }
}
