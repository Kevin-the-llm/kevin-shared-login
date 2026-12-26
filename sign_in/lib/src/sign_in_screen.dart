import 'package:material_ui/material_ui.dart';

import 'home_http.dart';
import 'kevin_login.dart';
import 'server_cas.dart';

/// Signs in, or throws why it didn't work. The address is empty on the web.
typedef SignIn = Future<void> Function(String typedAddress, String email, String password);

/// Turns "Trust certificates installed on this phone" on or off.
typedef UsePhoneCas = Future<ServerCas> Function(bool on);

/// Asks for the Kevin login, and on the phone for Kevin's address.
class SignInScreen extends StatefulWidget {
  const SignInScreen({
    super.key,
    required this.appName,
    required this.onSignIn,
    required this.asksAddress,
    required this.cas,
    this.logo,
    this.onDemo,
    this.onUsePhoneCas,
    this.borrowProblem,
  });

  final String appName;
  final SignIn onSignIn;

  /// The app's mark, above its name.
  final Widget? logo;

  /// Null offers no demo.
  final VoidCallback? onDemo;

  /// False on the web, where the page already comes from home.
  final bool asksAddress;

  final ServerCas cas;

  /// Null hides the switch, on the web.
  final UsePhoneCas? onUsePhoneCas;

  /// Why the login of another Kevin app could not be used, or null.
  final String? borrowProblem;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _address = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _isSigningIn = false;
  String? _problem;

  @override
  void dispose() {
    _address.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    final missing = _missingWords();
    if (missing != null) {
      setState(() => _problem = missing);
      return;
    }
    setState(() {
      _isSigningIn = true;
      _problem = null;
    });
    String? problem;
    try {
      await widget.onSignIn(_address.text, _email.text, _password.text);
    } on Exception catch (error) {
      problem = _wordsFor(error);
    }
    if (!mounted) return;
    setState(() {
      _isSigningIn = false;
      _problem = problem;
    });
  }

  /// What the person still has to type, or null.
  String? _missingWords() {
    if (widget.asksAddress && _address.text.trim().isEmpty) {
      return "Type Kevin's address, like kevin.example.com.";
    }
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      return 'Type your Kevin login and password.';
    }
    return null;
  }

  String _wordsFor(Exception error) {
    if (error is SignInFailed) return error.message;
    if (error is FormatException) {
      return "That isn't a Kevin address. It looks like kevin.example.com.";
    }
    if (error is UntrustedServer) {
      return "This app doesn't trust the certificate of Kevin's server. If your home uses its own "
          'certificate, install it on this phone and turn on the switch below.';
    }
    if (error is NotHome) return "Kevin can't be reached. Are you at home or on the VPN?";
    return "That didn't work. Check the login and try again.";
  }

  @override
  Widget build(BuildContext context) {
    final onUsePhoneCas = widget.onUsePhoneCas;
    final problem = _problem ?? widget.borrowProblem;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  _Welcome(appName: widget.appName, logo: widget.logo),
                  _buildFields(),
                  if (problem != null) _ProblemText(problem),
                  FilledButton(
                    onPressed: _isSigningIn ? null : _signIn,
                    style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                    child: Text(_isSigningIn ? 'Signing in…' : 'Sign in'),
                  ),
                  if (widget.onDemo != null)
                    TextButton(
                      onPressed: _isSigningIn ? null : widget.onDemo,
                      child: const Text('No server yet? Try the demo'),
                    ),
                  if (onUsePhoneCas != null)
                    _PhoneCaSwitch(
                      appName: widget.appName,
                      cas: widget.cas,
                      onChanged: onUsePhoneCas,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFields() => AutofillGroup(
    child: Column(
      spacing: 12,
      children: [
        if (widget.asksAddress)
          _LabeledField(
            label: "Kevin's address",
            hint: 'kevin.example.com',
            controller: _address,
            keyboardType: TextInputType.url,
          ),
        _LabeledField(
          label: 'Kevin login',
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.username],
        ),
        _LabeledField(
          label: 'Password',
          controller: _password,
          isPassword: true,
          autofillHints: const [AutofillHints.password],
          onSubmitted: (_) => _signIn(),
        ),
      ],
    ),
  );
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.appName, required this.logo});

  final String appName;
  final Widget? logo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        spacing: 8,
        children: [
          ?logo,
          Text(appName, style: theme.textTheme.headlineMedium),
          Text(
            'Sign in with your Kevin login, the same one as Kevin chat.',
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _LabeledField extends StatelessWidget {
  const _LabeledField({
    required this.label,
    required this.controller,
    this.hint,
    this.isPassword = false,
    this.keyboardType,
    this.autofillHints,
    this.onSubmitted,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final bool isPassword;
  final TextInputType? keyboardType;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    obscureText: isPassword,
    keyboardType: keyboardType,
    autofillHints: autofillHints,
    onSubmitted: onSubmitted,
    autocorrect: false,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      border: const OutlineInputBorder(),
    ),
  );
}

class _ProblemText extends StatelessWidget {
  const _ProblemText(this.words);

  final String words;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(words, style: TextStyle(color: Theme.of(context).colorScheme.error)),
  );
}

/// Lets the app trust a home server's own CA, installed on the phone.
class _PhoneCaSwitch extends StatefulWidget {
  const _PhoneCaSwitch({required this.appName, required this.cas, required this.onChanged});

  final String appName;
  final ServerCas cas;
  final UsePhoneCas onChanged;

  @override
  State<_PhoneCaSwitch> createState() => _PhoneCaSwitchState();
}

class _PhoneCaSwitchState extends State<_PhoneCaSwitch> {
  late ServerCas _cas = widget.cas;
  String? _problem;

  Future<void> _change(bool on) async {
    ServerCas cas = const ServerCas();
    String? problem;
    try {
      cas = await widget.onChanged(on);
    } on PhoneCasRefused {
      problem = "A certificate installed on this phone can't be used, so this stays off.";
    }
    if (!mounted) return;
    setState(() {
      _cas = cas;
      _problem = problem;
    });
  }

  String _explanation() {
    if (!_cas.usesPhoneCas) {
      return 'Turn this on if your home server uses its own certificate and you installed it on '
          'this phone.';
    }
    if (_cas.names.isEmpty) {
      return "No CA certificate is installed on this phone. Install your home server's CA in "
          "Android's settings, then come back.";
    }
    return '${widget.appName} trusts only: ${_cas.names.join(', ')}';
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Trust certificates installed on this phone'),
        subtitle: Text(_explanation()),
        value: _cas.usesPhoneCas,
        onChanged: _change,
      ),
      if (_problem != null) _ProblemText(_problem!),
    ],
  );
}
