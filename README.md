# kevin-shared-login

One sign-in for all the [Kevin](https://github.com/kevin-the-llm) apps on an
Android phone. Sign in to one, and the others open already signed in.

It is a Flutter plugin. The app where the person signed in keeps the login. The
others ask it for a short-lived access token whenever they need one. The
password and the login itself never move between apps, except for the picture
key below.

## Who is trusted

An app may ask, or be asked, only when both are true:

- its id is in the list in `KevinApps.kt`;
- it is signed with the same key as the app it talks to.

Both sides check. To add a Kevin app, add its id to `KevinApps.kt`, to
the plugin's `AndroidManifest.xml` and to `kevin_shared_login.dart`.

## Use it in an app

1. Add the plugin to `pubspec.yaml`, pinned to a commit:

   ```yaml
   kevin_shared_login:
     git:
       url: https://github.com/kevin-the-llm/kevin-shared-login
       path: plugin
       ref: <the full commit id>
   ```

2. Subclass `LoginProvider` in Kotlin. `startEngine` starts the app's Flutter
   engine without a screen. An app that keeps one engine for everything starts
   that one, so that there is only one login in memory.
3. Declare it in the app's manifest:

   ```xml
   <provider
       android:name=".CalendarLoginProvider"
       android:authorities="${applicationId}.login"
       android:exported="true"/>
   ```

4. Call `SharedLogin.startLending` at every start, also without a screen.
5. Without a login of its own, the app calls `SharedLogin.borrow`. When a
   service refuses the token, it passes that token to `borrow` for a new one.
6. When the person signs out, sign out this app first, then call
   `signOutOthers`. Before that, `countOtherWaitingChanges` says if another app
   would lose changes.

`app/` does all of this in two tiny apps.

## Rules for the apps

- Only an app with a login of its own lends. A borrowed login or the demo
  answers `signedOut`.
- Only the lender renews. LibreChat accepts each renewal key once, so a second
  app renewing with it would sign the person out.
- `pictureKey` is that renewal key. Only the Kevin app gets it, because
  LibreChat can ask for it with pictures. Never renew with it.
- Keep a lent token in memory, and out of logs.

## Where the code goes

The repo comes from
[repo-template](https://github.com/kevin-the-llm/repo-template), and has its
checks. It has no server, no website and no releases.

| Path | What |
| --- | --- |
| `plugin/` | The Flutter plugin |
| `app/` | Two tiny apps from one codebase, only for the checks |

| Check | What it does |
| --- | --- |
| `app` | `scripts/validate-app.sh`: the analyzer, the Dart tests and the Kotlin tests |
| `android` | `scripts/build-debug-apk.sh`: builds both tiny apps |
| `qa-phone` | `scripts/qa-phone.sh`: the two apps lend to each other on a test phone, and apps with another key are refused |
| `server`, `images`, `qa-website` | Pass with a message. The rulesets require them |

## License

Apache License 2.0. See [LICENSE](LICENSE).
