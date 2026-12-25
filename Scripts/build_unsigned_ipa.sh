#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

echo "==> Xcode version"
xcodebuild -version

echo "==> Generating Xcode project"
xcodegen generate --spec project.yml

rm -rf build Payload NBWeather.ipa
mkdir -p build

echo "==> Building unsigned iOS device app (arm64)"
if ! xcodebuild \
  -project NBWeather.xcodeproj \
  -scheme NBWeather \
  -configuration Release \
  -sdk iphoneos \
  -destination "generic/platform=iOS" \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" \
  build > build/xcodebuild.log 2>&1; then
  echo "==> BUILD FAILED, last 240 lines:"
  tail -n 240 build/xcodebuild.log
  exit 1
fi

tail -n 30 build/xcodebuild.log

APP_PATH="build/DerivedData/Build/Products/Release-iphoneos/NBWeather.app"
if [ ! -d "$APP_PATH" ]; then
  echo "ERROR: app bundle not found at $APP_PATH"
  find build/DerivedData/Build/Products -maxdepth 3 || true
  exit 1
fi

echo "==> Inspecting bundle"
file "$APP_PATH/NBWeather"
/usr/libexec/PlistBuddy -c "Print :CFBundleDisplayName" "$APP_PATH/Info.plist"
/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$APP_PATH/Info.plist"
ls -lh "$APP_PATH/index.html" || find "$APP_PATH" -name "index.html"

rm -rf "$APP_PATH/_CodeSignature" "$APP_PATH/embedded.mobileprovision" || true

mkdir -p Payload
cp -R "$APP_PATH" Payload/
zip -qry NBWeather.ipa Payload
ls -lh NBWeather.ipa
echo "==> Unsigned IPA ready: $(pwd)/NBWeather.ipa"
