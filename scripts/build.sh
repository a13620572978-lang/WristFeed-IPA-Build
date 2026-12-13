#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
spec=project.yml
name=WristFeed-unsigned.ipa
if [[ "${1:-}" == "--icloud" ]]; then
  spec=project-icloud.yml
  name=WristFeed-iCloud-unsigned.ipa
elif [[ "$#" -gt 0 ]]; then
  echo "Usage: bash scripts/build.sh [--icloud]" >&2
  exit 2
fi
for tool in xcodegen xcodebuild xcrun ditto plutil; do
  command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }
done
xcrun --sdk iphoneos --show-sdk-version
xcrun --sdk watchos --show-sdk-version
xcrun --sdk macosx swiftc Shared/Snapshot.swift Watch/FeedControls.swift tests/SnapshotTests.swift -o "$work/test-snapshot"
"$work/test-snapshot"
xcodegen generate --spec "$spec"
xcodebuild -scheme WristFeed -project WristFeed.xcodeproj \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$work/WristFeed.xcarchive" CODE_SIGNING_ALLOWED=NO archive
app="$work/WristFeed.xcarchive/Products/Applications/WristFeed.app"
watch="$app/Watch/WristFeedWatch.app"
check_platform() {
  local bundle="$1" platform="$2" binary
  binary="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$bundle/Info.plist")"
  test -x "$bundle/$binary"
  test "$(plutil -extract DTPlatformName raw "$bundle/Info.plist")" = "$platform"
}
check_platform "$app" iphoneos
check_platform "$watch" watchos
test "$(plutil -extract WKCompanionAppBundleIdentifier raw "$watch/Info.plist")" = "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")"
mkdir -p "$work/Payload" dist
ditto "$app" "$work/Payload/WristFeed.app"
ditto -c -k --keepParent --norsrc "$work/Payload" "$work/WristFeed-unsigned.ipa"
unzip -tq "$work/WristFeed-unsigned.ipa"
mv "$work/WristFeed-unsigned.ipa" "dist/$name"
echo "Created dist/$name"
