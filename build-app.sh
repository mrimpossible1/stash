#!/bin/zsh
# Builds dist/<CFBundleName>.app (Stash) and runs the self-tests.
#   ./build-app.sh            build, test, sign
#   SKIP_TESTS=1 ./build-app.sh
# The app's name lives in one place: CFBundleName in app/Info.plist.
set -euo pipefail
cd "$(dirname "$0")"

NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleName' app/Info.plist)"
EXEC="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' app/Info.plist)"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' app/Info.plist)"

# Other builds share this machine: 4 jobs by default, JOBS=2 when it's busy.
JOBS="${JOBS:-4}"
swift build -c release -j "$JOBS" --product Stash
swift build -c release -j "$JOBS" --product stash-selftest
BIN="$(swift build -c release --show-bin-path)"

# A stable certificate keeps macOS grants (Accessibility, Paste from Other Apps)
# and the keychain item's ACL across rebuilds; ad-hoc signatures change every
# build. SIGN_ID=- forces ad-hoc.
SIGN_ID="${SIGN_ID:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')}"

# codesign sometimes fails with errSecInternalComponent while another build signs; one retry.
sign() { codesign "$@" || { sleep 2; codesign "$@"; } }

if [[ -z "${SKIP_TESTS:-}" ]]; then
  mkdir -p bin
  cp "$BIN/stash-selftest" bin/stash-selftest
  sign --force --options runtime --timestamp=none --identifier "$BUNDLE_ID.selftest" --sign "${SIGN_ID:--}" bin/stash-selftest
  bin/stash-selftest
fi

APP="dist/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Stash" "$APP/Contents/MacOS/$EXEC"
cp app/Info.plist "$APP/Contents/Info.plist"
[[ -f app/AppIcon.icns ]] && cp app/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Hardened runtime: no injected libraries (DYLD_*), no unsigned code, no debugger attach.
sign --force --options runtime --timestamp=none --sign "${SIGN_ID:--}" "$APP"
codesign --verify --strict "$APP"
echo "Built $APP (signed: ${SIGN_ID:--})"
