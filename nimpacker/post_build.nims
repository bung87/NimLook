# NimPacker post-build hook for macOS bundles.
#
# NimPacker assembles the .app (host executable, Info.plist, embedded .appex)
# but does not sign. macOS requires the extension inside the app to be signed
# before the containing app, and notarization requires hardened runtime.
#
# Environment:
#   NIMLOOK_SIGN_IDENTITY   codesign identity (default "-", ad hoc)
#   NIMLOOK_TIMESTAMP       "1" to force --timestamp with a non-ad hoc identity
#   SKIP_CODESIGN           "1" to leave the bundle unsigned
#
# NimPacker invokes this script as:
#   nim e --hints:off -d:APP_DIR="<bundle path>" nimpacker/post_build.nims

import std/[os, strutils]

const APP_DIR {.strdefine.} = ""

if APP_DIR.len == 0:
  quit("post_build: APP_DIR is not defined")

if dirExists(APP_DIR) == false:
  quit("post_build: bundle not found: " & APP_DIR)

if getEnv("SKIP_CODESIGN") == "1":
  echo "post_build: SKIP_CODESIGN=1, leaving bundle unsigned"
  quit(0)

let codesignBin = findExe("codesign")
if codesignBin.len == 0:
  quit("post_build: codesign not found in PATH")

let projectDir = getCurrentDir()
let extDir = APP_DIR / "Contents" / "PlugIns" / "NimLookPreview.appex"
let entitlements = projectDir / "resources" / "NimLookPreview.entitlements"
if not dirExists(extDir):
  quit("post_build: extension bundle not found: " & extDir)
if not fileExists(entitlements):
  quit("post_build: entitlements not found: " & entitlements)

let identity = getEnv("NIMLOOK_SIGN_IDENTITY", "-")
let useTimestamp = getEnv("NIMLOOK_TIMESTAMP") == "1" or identity != "-"

proc shellQuote(s: string): string =
  "'" & s.replace("'", "'\\''") & "'"

proc runChecked(cmd: string) =
  # gorgeEx is the VM-compatible way to run a process from NimScript; it
  # returns combined output and the exit code without caching (cache = "").
  let (output, code) = gorgeEx(cmd)
  if output.strip().len > 0:
    echo output.strip()
  if code != 0:
    quit("post_build: command failed (" & $code & "): " & cmd)

proc sign(target, extra: string) =
  var cmd = codesignBin & " --force --sign " & shellQuote(identity) &
            " --options runtime" & extra & " " & shellQuote(target)
  if useTimestamp:
    cmd.add " --timestamp"
  runChecked(cmd)

# Apple's embedding rules: the nested extension is signed first, then the
# containing app. --deep is intentionally not used for signing; verification
# uses --deep to check every nested bundle.
sign(extDir, " --entitlements " & shellQuote(entitlements))
sign(APP_DIR, "")
runChecked(codesignBin & " --verify --deep --strict --verbose=2 " & shellQuote(APP_DIR))

echo "post_build: signed ", APP_DIR, " (identity: ", identity, ")"
