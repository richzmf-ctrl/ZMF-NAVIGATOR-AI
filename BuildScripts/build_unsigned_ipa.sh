#!/usr/bin/env bash
# Builds an UNSIGNED ZMFNavigator.ipa for later signing (Signulous, Sideloadly,
# AltStore or your own Apple Developer certificate).
# Requires macOS with Xcode 26+ and XcodeGen (brew install xcodegen).
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p build
xcodegen generate --spec project.yml

set +e
xcodebuild \
  -project ZMFNavigator.xcodeproj \
  -scheme ZMFNavigator \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build/DerivedData \
  -skipPackagePluginValidation \
  -skipMacroValidation \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build 2>&1 | tee build/xcodebuild.log
status=${PIPESTATUS[0]}
set -e

if [ "$status" -ne 0 ]; then
  # Surface compiler errors as GitHub annotations (first 40).
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    grep -E "^/.*:[0-9]+:[0-9]+: error:" build/xcodebuild.log | sort -u | head -40 | while IFS= read -r line; do
      file=$(echo "$line" | cut -d: -f1 | sed "s#^$PWD/##")
      ln=$(echo "$line" | cut -d: -f2)
      msg=$(echo "$line" | cut -d: -f5- | sed 's/^ error: //')
      echo "::error file=$file,line=$ln::$msg"
    done
    grep -E "error:" build/xcodebuild.log | grep -vE "^/.*:[0-9]+:[0-9]+: error:" | sort -u | head -10 | while IFS= read -r line; do
      echo "::error::$line"
    done
  fi
  echo "xcodebuild failed with status $status" >&2
  exit "$status"
fi

APP=$(find build/DerivedData/Build/Products/Release-iphoneos -maxdepth 1 -name "*.app" | head -1)
[ -d "$APP" ] || { echo "No .app produced" >&2; exit 1; }
rm -rf build/Payload && mkdir -p build/Payload
cp -R "$APP" build/Payload/
(cd build && rm -f ZMFNavigator-unsigned.ipa && zip -qry ZMFNavigator-unsigned.ipa Payload)
ls -lh build/ZMFNavigator-unsigned.ipa
echo "Unsigned IPA: build/ZMFNavigator-unsigned.ipa (must be signed before installing)"
