#!/bin/bash
# Build NimLook.app (host app + embedded Quick Look extension) with NimPacker.
#
# Usage: scripts/build.sh [arch]
#   arch: universal (default) | arm64 | amd64
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

for tool in nim nimble nimpacker codesign; do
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
echo "Building NimLook.app (target=macos, release, arch=$ARCH) with NimPacker..."
nimpacker build --target:macos --release "--arch:$ARCH" --icon:assets/logo.png

APP="$ROOT/build/macos/Release/NimLook.app"
if [ ! -d "$APP/Contents/PlugIns/NimLookPreview.appex" ]; then
  echo "error: build finished but $APP is missing the embedded extension" >&2
  exit 1
fi

echo "Built: $APP"
