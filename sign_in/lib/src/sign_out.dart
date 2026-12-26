import 'package:material_ui/material_ui.dart';

import 'kevin_sign_in.dart';

/// Signs out all the Kevin apps on the phone. Asks first when changes that home
/// doesn't have would be lost.
Future<void> askToSignOut(BuildContext context, KevinSignIn signIn) async {
  // The screen with the button is gone after the sign-out.
  final messenger = ScaffoldMessenger.of(context);
  final waitingCount = await signIn.countWaitingChanges();
  if (waitingCount > 0) {
    if (!context.mounted || !await _agreesToLose(context, waitingCount)) return;
  }
  final everyAppAnswered = await signIn.signOut();
  if (everyAppAnswered) return;
  messenger.showSnackBar(
    const SnackBar(
      content: Text('Another Kevin app did not answer. Open it to sign out there too.'),
    ),
  );
}

Future<bool> _agreesToLose(BuildContext context, int waitingCount) async {
  final changes = waitingCount == 1 ? 'A change was' : '$waitingCount changes were';
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      content: Text('$changes not sent home yet. Signing out deletes what is only on this phone.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Stay signed in'),
        ),
        TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Sign out')),
      ],
    ),
  );
  return answer ?? false;
}
