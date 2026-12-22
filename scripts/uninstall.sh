#!/bin/bash
# Remove NimLook.app from /Applications and unregister its Quick Look extension.
set -euo pipefail

DEST="/Applications/NimLook.app"
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

pkill -x nimlook >/dev/null 2>&1 || true
if [ -d "$DEST/Contents/PlugIns/NimLookPreview.appex" ]; then
  pluginkit -r "$DEST/Contents/PlugIns/NimLookPreview.appex" >/dev/null 2>&1 || true
fi
"$LSREG" -f -R -u "$DEST" >/dev/null 2>&1 || true

if [ -e "$DEST" ]; then
  if [ -w /Applications ] && [ -w "$DEST" ]; then
    rm -rf "$DEST"
  else
    sudo rm -rf "$DEST"
  fi
fi

killall pkd >/dev/null 2>&1 || true
echo "Uninstalled NimLook from $DEST"
