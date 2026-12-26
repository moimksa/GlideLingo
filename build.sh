#!/bin/bash
# Build a native app with Apple's toolchain. No network access or API key required.
set -euo pipefail
cd "$(dirname "$0")"
out="$PWD/.build"
mkdir -p "$out"
tmp="$(mktemp -d "$out/build.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
name=GlideLingo
sources=(Sources/*/*.swift)
flags=(-swift-version 5 -target arm64-apple-macosx15.2 -module-name GlideLingo)
plugin="/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/usr/lib/swift/host/plugins"
if [[ -f "$plugin/libSwiftUIMacros.dylib" ]]; then flags+=(-plugin-path "$plugin"); fi
case "${1:-release}" in
    test) name=GlideLingoChecks; flags+=(-D CHECKS); sources+=(Tests/*.swift) ;;
    release) flags+=(-O -whole-module-optimization) ;;
    debug) flags+=(-g) ;;
    *) echo 'Usage: ./build.sh [release|debug|test]' >&2; exit 64 ;;
esac
app="$tmp/$name.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$tmp/AppIcon.iconset"
cp Resources/Info.plist "$app/Contents/"
cp Resources/PrivacyInfo.xcprivacy "$app/Contents/Resources/"
if [[ "$name" == GlideLingoChecks ]]; then
    plutil -replace CFBundleIdentifier -string io.github.moimksa.GlideLingo.tests "$app/Contents/Info.plist"
fi
xcrun swiftc "${flags[@]}" Tools/{Icon,Mark}.swift -o "$tmp/DrawIcon"
"$tmp/DrawIcon" "$tmp/AppIcon.iconset"
iconutil -c icns "$tmp/AppIcon.iconset" -o "$app/Contents/Resources/GlideLingo.icns"
xcrun swiftc "${flags[@]}" "${sources[@]}" -o "$app/Contents/MacOS/GlideLingo"
identity="${SIGN_IDENTITY:--}"
if [[ "$name" == GlideLingoChecks ]]; then identity=-; fi
codesign --force --sign "$identity" --timestamp=none "$app"
codesign --verify --strict --deep "$app"
# Keep the previous product until compilation and signing both succeed.
if [[ -e "$out/$name.app" ]]; then mv "$out/$name.app" "$tmp/previous.app"; fi
mv "$app" "$out/$name.app"
echo "$out/$name.app"
if [[ "$name" == GlideLingoChecks ]]; then
    mkdir -p "$out/previews"
    cd "$out/previews"
    "$out/$name.app/Contents/MacOS/GlideLingo"
fi
