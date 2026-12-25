# repo-template

A starting point for a new Kevin app: a Flutter app for Android and the web,
with a small Python server. Its CI and CD are
[kevin-email](https://github.com/kevin-the-llm/kevin-email)'s, made generic.
The shared parts live in
[kevin-the-llm/.github](https://github.com/kevin-the-llm/.github).

## Start a new repo

1. Click **Use this template** and make the repo in `kevin-the-llm`. Its name
   becomes the name of the images and the APK, so use lower case.
2. Clone it and run `./setup.sh kevin-the-llm/NEW-REPO` once, as an admin. It
   applies the repo settings and the rulesets, and lists missing secrets.
3. Add the missing secrets. An organization secret may only need the new repo
   added to its repository list. Install the merge, security and release bots
   on the repo. After step 2 nothing merges without them.
4. Give the app its own name with
   `scripts/rename-app.sh kevincalendar "Kevin Calendar"`. The id becomes the
   Android application id, which can't change after the first release.
5. Fill in `project_context` in the two Claude review workflows, and replace
   this README and the launcher icons.

## Where the code goes

The app opens on an empty first screen, and the server only answers its health
check. Everything around them is real: it builds, passes its tests and ships.

| Path | What |
| --- | --- |
| `app/` | The Flutter app, for Android and the web. The release APK is built unsigned, and `scripts/build-apk.sh` signs it |
| `server/` | The Python server, its `requirements.txt`, `requirements-dev.txt` and `tests/` |
| `web/` | The image that serves the app's web build, built from the repo root |

A repo that needs no server or website can delete that folder. Its checks then
pass with a message.

## What a pull request goes through

| Check | What it does | Required |
| --- | --- | --- |
| `server` | `scripts/test-server.sh`: the server's tests, in its own Python image | yes |
| `app` | `scripts/validate-app.sh`: the analyzer and the Dart tests | yes |
| `android` | `scripts/build-debug-apk.sh` | yes |
| `images` | `scripts/build-images.sh`, build only | yes |
| `qa-phone` | `scripts/qa-phone.sh`: uses the real app on a test phone | yes |
| `qa-website` | `scripts/qa-website.sh`: uses the real website in Chrome | yes |
| `review / review` | Claude code review. Clean: the merge bot approves and turns on auto-merge | yes |
| `security-review / security-review` | Claude security review. Clean: the security bot approves | yes |
| `pr-title / pr-title` | The title is a Conventional Commit | no |
| `description / description` | The description has no project-thread line | no |

Both QA checks run the steps in `app/integration_test/qa_test.dart`. A pull
request that adds a screen adds a step for it there. Nothing starts the server
for them yet, because the app does not use it.

Keep the job ids as they are, or the check names stop matching the rulesets in
`.github/rulesets/`.

The release bot's own pull requests skip every check. The rulesets let that bot
(app id 6191379), and no one else, merge without them. Only that bot can push to
its `release-please--` branches, so no one can slip code into such a merge.

## Releases

A `fix:` or `feat:` title that lands on main ships a release. release-please
opens a PR that bumps `VERSION` and writes `CHANGELOG.md`, and the release bot
merges it at once. The first release is 0.1.0. Then `release.yml`:

1. pushes `ghcr.io/kevin-the-llm/<repo>:<version>` and `<repo>-web:<version>`;
2. builds and signs `<repo>-<version>.apk` and `.aab`. Without the
   `ANDROID_SIGNING_*` secrets it makes no APK;
3. signs SLSA build provenance for all of them;
4. makes the GitHub release `v<version>`;
5. starts the Publish workflow in
   [fdroid](https://github.com/kevin-the-llm/fdroid).

F-Droid offers the app only once `fdroid` knows it: add the repo to
`source_repositories` in its `scripts/fetch-apks.sh`, and add a
`metadata/<application id>.yml`.

A release takes about 12 minutes. What merges in the meantime ships in the next
one. If it changes a workflow file, GitHub may refuse to create the release
that is running (HTTP 403), and the next push to `main` makes it instead.

The release workflows do nothing in this repo while it is marked as a
template, or in a new repo while `VERSION` is 0.0.0.

## License

Apache License 2.0. See [LICENSE](LICENSE).
