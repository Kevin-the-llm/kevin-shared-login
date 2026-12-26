#!/usr/bin/env bash
# Checks on a real Android that two apps lend a login to each other, and that an
# app signed with another key gets nothing. Uses the two tiny apps in app/.
# Needs Flutter, the Android SDK in ANDROID_HOME, a JDK, and KVM (/dev/kvm).
#   scripts/qa-phone.sh
set -euo pipefail

mail_app="io.github.kevin_the_llm.kevinmail"
calendar_app="io.github.kevin_the_llm.kevincalendar"
example_activity="io.github.kevin_the_llm.sharedloginexample.MainActivity"
answer_timeout_seconds=90
phone_name="qa-phone"
# The emulator listens on the port in this name.
phone_serial="emulator-5554"
system_image="system-images;android-35;google_apis;x86_64"
sdk_tools="$ANDROID_HOME/cmdline-tools/latest/bin"
adb="$ANDROID_HOME/platform-tools/adb"
boot_timeout_seconds=600
# Without this, avdmanager and the emulator can look in different folders.
export ANDROID_AVD_HOME="$HOME/.android/avd"

download_phone_software() {
  # sdkmanager asks about each license. "yes" ends with an error once
  # sdkmanager stops reading, so pipefail must not see it.
  (yes || true) | "$sdk_tools/sdkmanager" --install emulator platform-tools "$system_image" > /dev/null
}

# Google's server sometimes cuts a download short.
install_phone_software() {
  local try
  for try in 1 2 3; do
    if download_phone_software; then
      return
    fi
    echo "Download $try of the test phone's software failed." >&2
    sleep 5
  done
  exit 1
}

make_phone() {
  mkdir -p "$ANDROID_AVD_HOME"
  # "no" answers its question about a custom hardware profile.
  echo no | "$sdk_tools/avdmanager" create avd --force \
    --name "$phone_name" --package "$system_image" --device pixel_6
}

start_phone() {
  "$ANDROID_HOME/emulator/emulator" -avd "$phone_name" -port 5554 \
    -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader_indirect &
  emulator_pid=$!
  trap stop_phone EXIT
}

stop_phone() {
  # The emulator may already be gone, which must not hide the test's result.
  kill "$emulator_pid" 2> /dev/null || true
}

wait_until_phone_is_ready() {
  local deadline=$((SECONDS + boot_timeout_seconds))
  local boot_completed=""
  while [ "$boot_completed" != "1" ]; do
    if ! kill -0 "$emulator_pid" 2> /dev/null; then
      echo "The test phone stopped while starting." >&2
      exit 1
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "The test phone did not start in $boot_timeout_seconds seconds." >&2
      exit 1
    fi
    sleep 2
    # adb fails until the phone answers.
    boot_completed=$("$adb" -s "$phone_serial" shell getprop sys.boot_completed 2> /dev/null || true)
  done
}

phone() {
  "$adb" -s "$phone_serial" "$@"
}

print_phone_log() {
  echo "The end of the test phone's log:" >&2
  phone logcat -d -b main,system,crash | tail -n 200 >&2
}

# Signs an APK again with a key made for this run, like a false Kevin app.
sign_with_another_key() {
  local apk="$1"
  local signed_apk="$2"
  local keystore="$work_directory/another-key.jks"
  local build_tools_directory
  build_tools_directory=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)
  if [ ! -f "$keystore" ]; then
    keytool -genkeypair -keystore "$keystore" -storepass password -alias another \
      -keyalg RSA -keysize 2048 -dname "CN=Another key"
  fi
  "$build_tools_directory/apksigner" sign --ks "$keystore" --ks-pass pass:password \
    --out "$signed_apk" "$apk"
}

install_apps() {
  local mail_apk="$1"
  local calendar_apk="$2"
  phone uninstall "$mail_app" > /dev/null 2>&1 || true
  phone uninstall "$calendar_app" > /dev/null 2>&1 || true
  phone install "$mail_apk"
  phone install "$calendar_apk"
}

# Opens the calendar only, so the plugin has to start the mail app by itself.
open_calendar() {
  phone logcat -c
  phone shell am start -n "$calendar_app/$example_activity" > /dev/null
}

expect_in_log() {
  local expected="$1"
  local deadline=$((SECONDS + answer_timeout_seconds))
  while ! phone logcat -d -s flutter:I | tr -d '\r' | grep -qE "$expected\$"; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "FAILED: the log never said \"$expected\"." >&2
      print_phone_log
      exit 1
    fi
    sleep 1
  done
  echo "ok: $expected"
}

check_lending() {
  echo "== Two apps with the same key"
  install_apps "$mail_apk" "$calendar_apk"
  open_calendar
  expect_in_log "QA first: lent token-1"
  expect_in_log "QA renewed: lent token-2"
  expect_in_log "QA after sign-out: signedOut"
  # From the mail app, which has no screen here.
  expect_in_log "QA vault: secret null false"
}

check_false_calendar() {
  echo "== A calendar signed with another key"
  install_apps "$mail_apk" "$work_directory/false-calendar.apk"
  open_calendar
  expect_in_log "QA first: signedOut"
}

check_false_mail() {
  echo "== A mail app signed with another key"
  install_apps "$work_directory/false-mail.apk" "$calendar_apk"
  open_calendar
  expect_in_log "QA first: signedOut"
}

# The adb shell is no Kevin app. This skips the borrower's own checks, so it
# shows that the lender refuses by itself.
check_stranger_is_refused() {
  echo "== A caller that is no Kevin app"
  install_apps "$mail_apk" "$calendar_apk"
  local answer
  answer=$(phone shell content call --uri "content://$mail_app.login" --method borrow 2>&1 || true)
  if ! grep -q "Only Kevin apps signed with the same key may ask" <<< "$answer"; then
    echo "FAILED: the lender did not refuse. It said: $answer" >&2
    exit 1
  fi
  echo "ok: refused"
}

build_apps() {
  (
    cd app
    flutter pub get --enforce-lockfile
    flutter build apk --debug --target-platform android-x64 --flavor mail
    flutter build apk --debug --target-platform android-x64 --flavor calendar
  )
  sign_with_another_key "$mail_apk" "$work_directory/false-mail.apk"
  sign_with_another_key "$calendar_apk" "$work_directory/false-calendar.apk"
}

main() {
  cd "$(dirname "$0")/.."
  work_directory=$(mktemp -d)
  mail_apk="app/build/app/outputs/flutter-apk/app-mail-debug.apk"
  calendar_apk="app/build/app/outputs/flutter-apk/app-calendar-debug.apk"

  install_phone_software
  make_phone
  build_apps
  start_phone
  wait_until_phone_is_ready

  check_lending
  check_false_calendar
  check_false_mail
  check_stranger_is_refused
  echo "All phone checks passed."
}

main "$@"
