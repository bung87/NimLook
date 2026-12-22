#!/bin/bash
# Build NimLook.app and package it into a DMG with NimPacker (create-dmg).
#
# Usage: scripts/package.sh [arch]
#   arch: universal (default) | arm64 | amd64
#
# The app is signed ad-hoc by nimpacker/post_build.nims after assembly and
# before the DMG is written. Set NIMLOOK_SIGN_IDENTITY to override.
# Output: dist/NimLook_<arch>.dmg
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

for tool in nim nimble nimpacker codesign lipo hdiutil create-dmg; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "error: required tool '$tool' not found in PATH" >&2
    exit 1
  fi
done

if [ ! -f "$ROOT/nimlook.nimble" ] || [ ! -f "$ROOT/nimpacker/meta.nims" ]; then
  echo "error: run this script from the NimLook repository" >&2
  exit 1
fi

ARCH="${1:-universal}"
ICON="$ROOT/assets/logo.png"
if [ ! -f "$ICON" ]; then
  echo "error: app icon not found: $ICON" >&2
  exit 1
fi

echo "Packaging NimLook (target=macos, release, arch=$ARCH) with NimPacker..."
# Ad-hoc signing unless a real identity is supplied explicitly.
export NIMLOOK_SIGN_IDENTITY="${NIMLOOK_SIGN_IDENTITY:--}"
nimpacker pack --target:macos --release "--arch:$ARCH" "--icon:$ICON"

APP="$ROOT/build/macos/Release/NimLook.app"
EXT="$APP/Contents/PlugIns/NimLookPreview.appex"
DMG="$ROOT/dist/NimLook_${ARCH}.dmg"

for f in "$APP" "$EXT" "$DMG"; do
  if [ ! -e "$f" ]; then
    echo "error: expected output missing: $f" >&2
    exit 1
  fi
done

echo "Verifying universal architectures..."
for bin in "$APP/Contents/MacOS/nimlook" "$EXT/Contents/MacOS/NimLookPreview"; do
  archs="$(lipo -archs "$bin")"
  echo "  $bin: $archs"
  if [ "$ARCH" = "universal" ] && { [[ "$archs" != *arm64* ]] || [[ "$archs" != *x86_64* ]]; }; then
    echo "error: $bin is not universal ($archs)" >&2
    exit 1
  fi
done

echo "Verifying code signature..."
codesign --verify --deep --strict --verbose=2 "$APP"

echo "Verifying DMG..."
hdiutil verify "$DMG"

echo "Packaged: $DMG"
