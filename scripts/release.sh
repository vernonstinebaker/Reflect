#!/bin/bash
# One-command release: version stamp → tests → Release builds → deploy to
# /Applications and the iPhone. Never run from a dirty tree.
#
# Usage:
#   scripts/release.sh [--skip-tests] [--skip-iphone]
# Env:
#   REFLECT_IPHONE_UDID  physical device UDID (default: placeholder — set REFLECT_IPHONE_UDID)
set -euo pipefail
cd "$(dirname "$0")/.."

SKIP_TESTS=0
SKIP_IPHONE=0
for arg in "$@"; do
  case "$arg" in
    --skip-tests) SKIP_TESTS=1 ;;
    --skip-iphone) SKIP_IPHONE=1 ;;
    *) echo "unknown option: $arg"; exit 2 ;;
  esac
done

TEAM="TEAMID"
IPHONE_UDID="${REFLECT_IPHONE_UDID:-REPLACE_WITH_UDID}"
BUNDLE_ID="plus.agility.Reflect.Mobile"

if [ -n "$(git status --porcelain)" ]; then
  echo "ERROR: working tree is dirty — commit or stash first." >&2
  exit 1
fi

echo "==> Stamping version from git HEAD"
./scripts/generate-version.sh

if [ "$SKIP_TESTS" -ne 1 ]; then
  echo "==> Unit tests"
  TEST_LOG=$(mktemp)
  if ! swift test > "$TEST_LOG" 2>&1; then
    echo "ERROR: unit tests failed — last lines:" >&2
    tail -20 "$TEST_LOG" >&2
    rm -f "$TEST_LOG"
    exit 1
  fi
  grep -E "Test run with" "$TEST_LOG" | tail -1 || true
  rm -f "$TEST_LOG"
fi

echo "==> Building macOS Release"
MAC_SETTINGS=$(xcodebuild -scheme ReflectApp -configuration Release -destination "platform=macOS" -showBuildSettings 2>/dev/null)
MAC_PRODUCTS=$(echo "$MAC_SETTINGS" | awk '/ BUILT_PRODUCTS_DIR =/{print $3; exit}')
xcodebuild -scheme ReflectApp -configuration Release -destination "platform=macOS" \
  -allowProvisioningUpdates DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Automatic build \
  | grep -E "BUILD" | tail -1
MAC_PRODUCTS=$(xcodebuild -scheme ReflectApp -configuration Release -destination "platform=macOS" -showBuildSettings 2>/dev/null | awk '/ BUILT_PRODUCTS_DIR =/{print $3; exit}')

echo "==> Deploying macOS to /Applications"
pkill -x Reflect 2>/dev/null || true
sleep 1
rm -rf /Applications/Reflect.app
ditto "$MAC_PRODUCTS/Reflect.app" /Applications/Reflect.app
echo "    installed $(stat -f %Sm /Applications/Reflect.app/Contents/MacOS/Reflect)"
open -gj /Applications/Reflect.app

echo "==> Building iOS Release (device)"
xcodebuild -scheme ReflectMobile -configuration Release -destination 'generic/platform=iOS' \
  -allowProvisioningUpdates DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Automatic build \
  | grep -E "BUILD" | tail -1
IOS_PRODUCTS=$(xcodebuild -scheme ReflectMobile -configuration Release -destination 'generic/platform=iOS' -showBuildSettings 2>/dev/null | awk '/ BUILT_PRODUCTS_DIR =/{print $3; exit}')

if [ "$SKIP_IPHONE" -ne 1 ]; then
  echo "==> Deploying to iPhone ($IPHONE_UDID)"
  INSTALL_LOG=$(mktemp)
  if xcrun devicectl device install app --device "$IPHONE_UDID" \
      "$IOS_PRODUCTS/Reflect.app" > "$INSTALL_LOG" 2>&1; then
    echo "    install clean"
  else
    echo "    INSTALL FAILED:" >&2
    tail -6 "$INSTALL_LOG" >&2
    rm -f "$INSTALL_LOG"
    exit 1
  fi
  rm -f "$INSTALL_LOG"
  if xcrun devicectl device process launch --device "$IPHONE_UDID" "$BUNDLE_ID" >/dev/null 2>&1; then
    echo "    launched"
  else
    echo "    not launched (device locked?) — app is installed; tap to launch"
  fi
fi

VERSION=$(grep isoDate Sources/App/GeneratedVersion.swift | sed 's/.*"\(.*\)".*/\1/')
COMMIT=$(grep commit Sources/App/GeneratedVersion.swift | sed 's/.*"\(.*\)".*/\1/')
echo "==> Released $VERSION ($COMMIT)"
