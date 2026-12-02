#!/usr/bin/env bash
# Downloads the prebuilt pdfium libraries the app loads at runtime (M6, D8) and puts them where
# the platform builds pick them up. The binaries are not in git (.gitignore); run this once after
# cloning and in CI before building. Re-running is cheap: present files are kept.
#
# Source: https://github.com/bblanchon/pdfium-binaries. pdfium and the libraries built into it are
# under permissive licenses (BSD, MIT, Apache-2.0, FreeType License, ...). Their texts are in
# assets/licenses/pdfium/ (committed, shown on the app's license page); this script refreshes them
# from each archive it downloads, so updating RELEASE shows license changes in `git diff`. The
# release is pinned and every archive is checked against its SHA-256; to update, change RELEASE and
# the sums together (and the pdfium API the Rust bindings in rust/src/engine/pdf.rs use must still
# exist).
#
# iOS and macOS (only on macOS, they need Xcode's tools): the iOS device and simulator frameworks
# are combined into rust_builder/ios/Frameworks/pdfium.xcframework, the macOS library is wrapped
# into rust_builder/macos/Frameworks/pdfium.framework; the fn_renderer pod embeds them in the app.
# pdfium needs iOS 17 / macOS 13, so the app targets those.
#
# Usage: tool/fetch_pdfium.sh [android] [linux] [windows] [ios] [macos]
#        (no argument: android, linux, windows, plus ios and macos on macOS)
set -euo pipefail

RELEASE="chromium/8125"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LICENSES="$ROOT/assets/licenses/pdfium"

# archive name | sha256 | file inside the archive | destination (relative to the repository)
ENTRIES=(
  "android-arm64|0495e57163429937caaee1bdd9b07924a7098dbd51d1b97645d124e349f097b4|lib/libpdfium.so|android/app/src/main/jniLibs/arm64-v8a/libpdfium.so"
  "android-arm|ac4ac5319ded88ba5d885747a6b2641e7f712c9797de0770465104abe4dbf7da|lib/libpdfium.so|android/app/src/main/jniLibs/armeabi-v7a/libpdfium.so"
  "android-x64|bd68707f29f2316c20f9d5c793b8731796a4a65408ac4d3c30bc606390354e41|lib/libpdfium.so|android/app/src/main/jniLibs/x86_64/libpdfium.so"
  "linux-x64|e1c3ce6e270cb5e0c20816b379ad9f2c1309972697c505f508de92bf5e7d6659|lib/libpdfium.so|third_party/pdfium/linux-x64/libpdfium.so"
  "win-x64|9a964261760cff52570aabf038ab346d3a5034dd8b30d0d5fe8861235d356b8b|bin/pdfium.dll|third_party/pdfium/win-x64/pdfium.dll"
  "ios-device-arm64|a9ab2295c65005d6fe81b11a172645160a5194ae55d1ffdf8444dd27124aad23|lib/pdfium.framework|third_party/pdfium/ios-device-arm64/pdfium.framework"
  "ios-simulator-arm64|b2b5f0c918f661b9fe8de7dba3d3fee7d7df61db3247cfb0f3f910077af54f1b|lib/pdfium.framework|third_party/pdfium/ios-simulator-arm64/pdfium.framework"
  "ios-simulator-x64|9ecdaf60af15bd51ace0c00ca829cec764307d3963a9c0764f9e803464ee217a|lib/pdfium.framework|third_party/pdfium/ios-simulator-x64/pdfium.framework"
  "mac-univ|0cf06803b9a4acc489fc967a1b05990622ca1cf41fa027ff9cc89eeab9b19279|lib/libpdfium.dylib|third_party/pdfium/mac-univ/libpdfium.dylib"
)

on_mac=false
[ "$(uname -s)" = Darwin ] && on_mac=true

platforms=("$@")
if [ ${#platforms[@]} -eq 0 ]; then
  platforms=(android linux windows)
  $on_mac && platforms+=(ios macos)
fi
for p in "${platforms[@]}"; do
  case "$p" in
    android|linux|windows) ;;
    ios|macos) $on_mac || { echo "pdfium: $p needs macOS (Xcode tools)" >&2; exit 1; } ;;
    *) echo "pdfium: unknown platform $p" >&2; exit 1 ;;
  esac
done
wanted_platform() {
  local p
  for p in "${platforms[@]}"; do [ "$p" = "$1" ] && return 0; done
  return 1
}
wanted() {
  case "$1" in
    android-*) wanted_platform android ;;
    linux-*) wanted_platform linux ;;
    win-*) wanted_platform windows ;;
    ios-*) wanted_platform ios ;;
    mac-*) wanted_platform macos ;;
    *) return 1 ;;
  esac
}

# sha256sum on Linux and Windows (Git Bash), shasum on macOS.
check_sum() {
  if command -v sha256sum >/dev/null; then
    echo "$1  $2" | sha256sum -c --quiet -
  else
    echo "$1  $2" | shasum -a 256 -c --quiet -
  fi
}

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

for entry in "${ENTRIES[@]}"; do
  IFS='|' read -r archive sum inner dest <<<"$entry"
  wanted "$archive" || continue
  if [ -e "$ROOT/$dest" ]; then
    echo "pdfium: $dest present"
    continue
  fi
  file="$tmp/pdfium-$archive.tgz"
  echo "pdfium: downloading $archive ($RELEASE)"
  curl -fsSL -o "$file" "https://github.com/bblanchon/pdfium-binaries/releases/download/${RELEASE/\//%2F}/pdfium-$archive.tgz"
  check_sum "$sum" "$file"
  mkdir -p "$tmp/$archive" "$(dirname "$ROOT/$dest")" "$LICENSES"
  tar -xzf "$file" -C "$tmp/$archive" "$inner" licenses LICENSE
  rm -rf "${ROOT:?}/$dest"
  cp -R "$tmp/$archive/$inner" "$ROOT/$dest"
  cp "$tmp/$archive"/licenses/* "$LICENSES/"
  cp "$tmp/$archive/LICENSE" "$LICENSES/pdfium-binaries.txt"
done

# iOS: one framework for devices, one for the simulator (arm64 + x86_64), as an xcframework.
if wanted_platform ios; then
  out="$ROOT/rust_builder/ios/Frameworks/pdfium.xcframework"
  if [ -e "$out" ]; then
    echo "pdfium: rust_builder/ios/Frameworks/pdfium.xcframework present"
  else
    p="$ROOT/third_party/pdfium"
    sim="$tmp/ios-simulator/pdfium.framework"
    mkdir -p "$(dirname "$sim")"
    cp -R "$p/ios-simulator-arm64/pdfium.framework" "$sim"
    lipo -create "$p/ios-simulator-arm64/pdfium.framework/pdfium" "$p/ios-simulator-x64/pdfium.framework/pdfium" -output "$sim/pdfium"
    mkdir -p "$(dirname "$out")"
    xcodebuild -create-xcframework -framework "$p/ios-device-arm64/pdfium.framework" -framework "$sim" -output "$out" >/dev/null
    echo "pdfium: built rust_builder/ios/Frameworks/pdfium.xcframework"
  fi
fi

# macOS: the archive has a bare library; wrapped into a (versioned) framework so the pod can embed it.
if wanted_platform macos; then
  out="$ROOT/rust_builder/macos/Frameworks/pdfium.framework"
  if [ -e "$out" ]; then
    echo "pdfium: rust_builder/macos/Frameworks/pdfium.framework present"
  else
    version="$(echo "$RELEASE" | cut -d/ -f2)"
    mkdir -p "$out/Versions/A/Resources"
    cp "$ROOT/third_party/pdfium/mac-univ/libpdfium.dylib" "$out/Versions/A/pdfium"
    install_name_tool -id @rpath/pdfium.framework/Versions/A/pdfium "$out/Versions/A/pdfium"
    cat >"$out/Versions/A/Resources/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>pdfium</string>
  <key>CFBundleIdentifier</key><string>io.github.bblanchon.pdfium</string>
  <key>CFBundleName</key><string>pdfium</string>
  <key>CFBundlePackageType</key><string>FMWK</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
</dict>
</plist>
PLIST
    ln -s A "$out/Versions/Current"
    ln -s Versions/Current/pdfium "$out/pdfium"
    ln -s Versions/Current/Resources "$out/Resources"
    echo "pdfium: built rust_builder/macos/Frameworks/pdfium.framework"
  fi
fi
echo "pdfium: done"
