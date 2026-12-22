#!/bin/bash
# Install NimLook.app into /Applications and register its Quick Look extension.
#
# Usage: scripts/install.sh [path-to-NimLook.app]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="${1:-$ROOT/build/macos/Release/NimLook.app}"
DEST="/Applications/NimLook.app"
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

if [ ! -d "$SRC" ]; then
  echo "error: bundle not found at $SRC" >&2
  echo "Build it first with scripts/build.sh" >&2
  exit 1
fi
if [ ! -d "$SRC/Contents/PlugIns/NimLookPreview.appex" ]; then
  echo "error: $SRC does not contain Contents/PlugIns/NimLookPreview.appex" >&2
  exit 1
fi
if ! codesign --verify --deep --strict "$SRC" >/dev/null 2>&1; then
  echo "error: signature verification failed for $SRC" >&2
  exit 1
fi

pkill -x nimlook >/dev/null 2>&1 || true

if [ -w /Applications ]; then
  rm -rf "$DEST"
  ditto "$SRC" "$DEST"
else
  echo "Administrator privileges are required to write to /Applications."
  sudo rm -rf "$DEST"
  sudo ditto "$SRC" "$DEST"
fi

# Register the app and its embedded extension, then let pkd rediscover it.
# pkd is a per-user LaunchAgent managed by launchd; it restarts on its own.
"$LSREG" -f -R -u "$DEST" >/dev/null 2>&1 || true
"$LSREG" -f "$DEST" >/dev/null 2>&1 || true
killall pkd >/dev/null 2>&1 || true
sleep 1
pluginkit -a "$DEST/Contents/PlugIns/NimLookPreview.appex" >/dev/null 2>&1 || true
sleep 1

open "$DEST"

echo "Installed: $DEST"
echo "If Quick Look does not use NimLook yet:"
echo "  1. Open System Settings > Privacy & Security > Extensions > Quick Look and enable NimLook."
echo "  2. Select a .nimble, .nims or nimble.paths file in Finder and press Space."
