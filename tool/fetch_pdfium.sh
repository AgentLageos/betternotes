#!/usr/bin/env bash
# Downloads the prebuilt pdfium libraries the app loads at runtime (M6, D8) and puts them where
# the platform builds pick them up. The binaries are not in git (.gitignore); run this once after
# cloning and in CI before building. Re-running is cheap: present files are kept.
#
# Source: https://github.com/bblanchon/pdfium-binaries. pdfium and the libraries built into it are
# under permissive licenses (BSD, MIT, Apache-2.0, FreeType License, ...). Their texts are in
# assets/licenses/pdfium/ (committed, shown on the app's license page); this script refreshes them
# from each archive it downloads, so updating RELEASE shows license changes in `git diff`. The release is pinned and every archive is checked
# against its SHA-256; to update, change RELEASE and the sums together (and the pdfium API the
# Rust bindings in rust/src/engine/pdf.rs use must still exist).
#
# Usage: tool/fetch_pdfium.sh [android] [linux] [windows]   (no argument: all)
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
)

platforms=("$@")
[ ${#platforms[@]} -eq 0 ] && platforms=(android linux windows)
wanted() {
  local archive=$1 p
  for p in "${platforms[@]}"; do
    case "$p:$archive" in
      android:android-*|linux:linux-*|windows:win-*) return 0 ;;
    esac
  done
  return 1
}

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

for entry in "${ENTRIES[@]}"; do
  IFS='|' read -r archive sum inner dest <<<"$entry"
  wanted "$archive" || continue
  if [ -f "$ROOT/$dest" ]; then
    echo "pdfium: $dest present"
    continue
  fi
  file="$tmp/pdfium-$archive.tgz"
  echo "pdfium: downloading $archive ($RELEASE)"
  curl -fsSL -o "$file" "https://github.com/bblanchon/pdfium-binaries/releases/download/${RELEASE/\//%2F}/pdfium-$archive.tgz"
  echo "$sum  $file" | sha256sum -c --quiet -
  mkdir -p "$tmp/$archive" "$(dirname "$ROOT/$dest")" "$LICENSES"
  tar -xzf "$file" -C "$tmp/$archive" "$inner" licenses LICENSE
  cp "$tmp/$archive/$inner" "$ROOT/$dest"
  cp "$tmp/$archive"/licenses/* "$LICENSES/"
  cp "$tmp/$archive/LICENSE" "$LICENSES/pdfium-binaries.txt"
done
echo "pdfium: done"
