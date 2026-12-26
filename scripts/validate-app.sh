#!/usr/bin/env bash
# validate-app.sh -- the checks that need no phone: the analyzer, the Dart tests
# of both packages and the plugin's Kotlin tests.
# CI runs this file, so a new check is an edit here, not to the workflow.
#
#   ./scripts/validate-app.sh    # from anywhere; needs the Android SDK and
#                                # Flutter 3.50 on PATH
#                                # (scripts/install-flutter.sh prints where)
set -euo pipefail

test_dart_code() {
  local package_directory="$1"
  (
    cd "$package_directory"
    flutter pub get
    flutter analyze
    flutter test
  )
}

# A plugin has no Gradle build of its own, so its tests run from the app's.
test_kotlin_code() {
  (
    cd app
    flutter pub get --enforce-lockfile
    flutter analyze
    # Makes the Gradle files that the next step needs.
    flutter build apk --config-only --debug --flavor calendar
    cd android
    ./gradlew :kevin_shared_login:testDebugUnitTest
  )
}

main() {
  cd "$(dirname "$0")/.."
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    # The checkout belongs to another user than the container's root.
    git config --global --add safe.directory '*'
  fi
  test_dart_code plugin
  test_dart_code sign_in
  test_kotlin_code
  echo "All app checks passed."
}

main "$@"
