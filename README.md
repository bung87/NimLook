# NimLook

A native macOS Quick Look extension that previews Nim configuration and package
files in Finder with Space — no editor, no embedded browser, no Electron.

NimLook is written in Nim. The preview logic (detection, decoding, lexing,
`nimble.paths` parsing, document building) is platform-neutral Nim; the native
macOS layer is Nim calling Foundation/AppKit/QuickLookUI through the Objective-C
runtime. There is no Swift or Objective-C source in the product. The bundle is
assembled with [NimPacker](https://github.com/nimpacker/nimpacker).

## Supported files

| File | Preview |
|---|---|
| `.nimble` | Nimble package definition, syntax-highlighted Nim source |
| `.nims` | NimScript, syntax-highlighted Nim source |
| `nimble.paths` | Structured view of configured package search paths (numbered paths, `--noNimblePath` configuration, unrecognised lines with line numbers) plus the original file verbatim |

`nimble.paths` is matched by exact file name inside the extension. macOS only
matches the last filename extension (`paths`), so any other `.paths` file is
routed to NimLook and then shown as **Unsupported file** rather than being
previewed as if it were a Nimble paths file. The full reasoning and the
experiments behind it are in [docs/limitations.md](docs/limitations.md).

All previews are read-only. NimLook never executes `.nimble` or `.nims` files,
never modifies them, makes no network requests and collects no telemetry.

## Requirements

- macOS 13 or later (Apple Silicon and Intel)
- [Nim](https://nim-lang.org) >= 2.0 (developed with 2.2.12)
- `nimble` and the `darwin` Nim package (>= 0.2.4, pulled in as a dependency)
- [NimPacker](https://github.com/nimpacker/nimpacker) 0.2.x, git `master` (the
  app-extension support used by `nimpacker/meta.nims` is newer than v0.2.9)
- Xcode command line tools (`codesign`; clang is driven by Nim)
- [create-dmg](https://github.com/create-dmg/create-dmg) (`brew install create-dmg`)
  for DMG packaging

## Build

```sh
scripts/build.sh            # universal (arm64 + x86_64), release
scripts/build.sh arm64      # single architecture
scripts/build.sh amd64
```

The script fails fast if `nim`, `nimble`, `nimpacker` or `codesign` is missing,
then runs:

```sh
nimpacker build --target:macos --release --arch:universal --icon:assets/logo.png
```

and checks that `build/macos/Release/NimLook.app` contains the embedded
extension. The result is:

```
build/macos/Release/NimLook.app
├── Contents/
│   ├── Info.plist                     # UTI exports, document types, min macOS 13
│   ├── MacOS/nimlook                  # host app (universal)
│   ├── Resources/app.icns             # generated from assets/logo.png
│   └── PlugIns/NimLookPreview.appex/  # Quick Look extension (universal)
│       ├── Info.plist                 # NSExtension: com.apple.quicklook.preview
│       └── MacOS/NimLookPreview
```

How the bundle is produced is described in
[docs/architecture.md](docs/architecture.md#packaging).

### Package a Universal DMG

```sh
scripts/package.sh          # dist/NimLook_universal.dmg (ad-hoc signed)
scripts/package.sh arm64    # dist/NimLook_arm64.dmg
scripts/package.sh amd64
```

The script runs `nimpacker pack --target:macos --release --arch:<arch>
--icon:assets/logo.png`, which rebuilds the app, signs it ad-hoc (unless
`NIMLOOK_SIGN_IDENTITY` names a real identity), then creates the DMG with
`create-dmg` (the `.app` plus an `Applications` drop link and the volume icon).
It verifies the universal slices with `lipo`, the signature with
`codesign --verify --deep --strict` and the image with `hdiutil verify`.

## Continuous integration

`.github/workflows/ci.yml` runs on `macos-15-intel` (Intel macOS avoids the
arm64 hosted-runner capacity queue; `config.nims` makes universal builds work
from either host architecture) for pushes to `main`/`master`, tags `v*`, pull
requests and manual dispatch:

1. `jiro4989/setup-nim-action@v2` installs the prebuilt Nim 2.2.12 binaries
   (no compiler bootstrap or choosenim).
2. `create-dmg` is installed with Homebrew; dependencies are resolved with
   `nimble install -d -y` + `nimble setup` and NimPacker is installed from the
   pinned `nimpacker` commit that supports app extensions.
3. `scripts/test.sh` runs the unit tests.
4. `scripts/package.sh universal` builds and ad-hoc signs the universal app and
   packages `dist/NimLook_universal.dmg`.
5. The workflow mounts the DMG and verifies the embedded extension, the
   `Applications` link, both universal binaries and the ad-hoc signature, then
   uploads the DMG as an artifact. Pushing a `v*` tag also attaches the DMG to
   a GitHub Release.

## Install and activate

```sh
scripts/install.sh
```

The script verifies the bundle and its signature, copies it to
`/Applications/NimLook.app` (requesting administrator rights if needed),
re-registers it with LaunchServices, restarts `pkd` (the Quick Look daemon,
which launchd brings back automatically), registers the extension with
`pluginkit` and opens NimLook.

Then, if Quick Look does not pick up NimLook immediately:

1. Open **System Settings > Privacy & Security > Extensions > Quick Look**.
2. Turn on **NimLook**. (The host app's *Open Extensions Settings* button
   opens this pane.)
3. Select a `.nimble`, `.nims` or `nimble.paths` file in Finder and press
   **Space**.

The app must stay in `/Applications` (or at least somewhere LaunchServices
scans); the extension is discovered inside its `Contents/PlugIns` directory.
If Finder still shows the generic icon for a file, restart Finder
(`killall Finder`) so it re-reads the new type declarations.

To remove NimLook:

```sh
scripts/uninstall.sh
```

It unregisters the extension, removes `/Applications/NimLook.app` and restarts
`pkd`.

## Tests

```sh
scripts/test.sh
```

Runs the platform-neutral unit tests for the preview core and document model
(504 checks: file-type detection, strict UTF-8/UTF-16 decoding and error
offsets, lexer tokens and robustness on truncated/random input, `nimble.paths`
parsing, preview assembly for empty/binary/oversized/missing files, document
structure and truncation notice). The tests do not need AppKit.

For visual checks without Finder, `tools/render_preview.nim` drives the real
extension controller off-screen and writes light and dark PNGs:

```sh
nim c -r --path:src tools/render_preview.nim -- tests/fixtures/demo.nimble /tmp/nimble [width height [scrollY]]
```

## Code signing

NimPacker does not sign; `nimpacker/post_build.nims` signs the bundle after it
is assembled. The nested extension is signed first with its entitlements
(`resources/NimLookPreview.entitlements`: App Sandbox plus read-only access to
user-selected files), then the containing app, both with the hardened runtime
(`--options runtime`). The hook finally runs
`codesign --verify --deep --strict`.

| Environment variable | Meaning |
|---|---|
| `NIMLOOK_SIGN_IDENTITY` | Identity passed to `codesign --sign`. Default `-` (ad-hoc, local use only). For distribution use `Developer ID Application: ...`. |
| `NIMLOOK_TIMESTAMP` | `1` forces `--timestamp`. It is already enabled whenever the identity is not `-`. |
| `SKIP_CODESIGN` | `1` leaves the bundle unsigned (useful for inspecting packaging). |

```sh
NIMLOOK_SIGN_IDENTITY="Developer ID Application: Example Corp (TEAMID)" scripts/build.sh
```

## Notarization

Ad-hoc signed builds run locally after installation, but they are not
notarizable and are rejected by Gatekeeper when downloaded. Distribution needs:

1. A **Developer ID Application** certificate in the login keychain and a
   Developer ID team (the `TEAMID` above).
2. A build signed with that identity. The post-build hook already passes
   `--options runtime` and `--timestamp`, which notarization requires; do not
   disable them.
3. Submission of the signed app (zipped, since notarization takes the app
   bundle itself; `scripts/package.sh` is for the ad-hoc DMG):

   ```sh
   NIMLOOK_SIGN_IDENTITY="Developer ID Application: Example Corp (TEAMID)" scripts/build.sh
   ditto -c -k --keepParent build/macos/Release/NimLook.app build/NimLook.zip
   xcrun notarytool submit build/NimLook.zip \
     --keychain-profile "nimlook-notary" --wait
   xcrun stapler staple build/macos/Release/NimLook.app
   xcrun stapler validate build/macos/Release/NimLook.app
   spctl --assess --type execute --verbose build/macos/Release/NimLook.app
   ```

   The keychain profile is created once with
   `xcrun notarytool store-credentials nimlook-notary --apple-id ... --team-id ...`.
4. Redistributing the stapled app. Gatekeeper verifies the outer signature,
   the nested extension signature and the hardened runtime automatically.

Notarization has **not** been exercised in this repository because it needs a
Developer ID certificate and team credentials. The ad-hoc universal build has
been verified with `codesign --verify --deep --strict` and runs through the
real Quick Look pipeline (see below).

## What has been verified

- `scripts/test.sh` passes.
- `scripts/build.sh` produces a universal (`arm64` + `x86_64`) app with the
  extension embedded in `Contents/PlugIns`; both executables are universal;
  `codesign --verify --deep --strict` succeeds; the extension runs sandboxed
  with the read-only entitlement above.
- The installed release build was exercised through the real Quick Look
  pipeline (`QLPreviewView` from a small test host, which asks `pkd` to load
  the registered extension): `.nimble` and `.nims` render highlighted source
  with indentation preserved; `nimble.paths` renders the structured view; an
  unrelated `other.paths` renders "Unsupported file"; a 1.25 MB `.nims` renders
  the first 512 KiB with the truncation notice; light and dark appearances both
  render; the x86_64 slice was also run under Rosetta with identical output.
- Finder's own Space keypress could not be automated in the development
  environment (Apple Events to Finder are blocked by TCC there), so the
  preview panel was verified through `QLPreviewView` instead. That is the same
  extension-resolution path Finder uses.

## Project layout

```
nimlook.nimble              Nim package metadata
config.nims                 universal-build arch flags per target slice
assets/logo.png             app icon source (NimPacker generates app.icns)
.github/workflows/ci.yml    GitHub Actions: macOS tests + Universal DMG
src/nimlook.nim             host app entry point
src/nimlook/
  core/                     platform-neutral preview core (no AppKit)
    types.nim               data types for previews, tokens, path entries
    detect.nim              file kind from exact name / extension
    textdecode.nim          strict UTF-8 and UTF-16 decoding, newline handling
    lexer.nim               tolerant Nim/NimScript tokenizer
    paths.nim               nimble.paths parser
    preview.nim             bounded file read, truncation, preview assembly
  ui/
    styledtext.nim          platform-neutral styled text model
    document.nim            builds documents for code, paths, messages
  native/
    objc.nim                Objective-C runtime messaging helpers
    attributed.nim          StyleId -> NSAttributedString
    textview.nim            NSTextView in NSScrollView, layout and fitting
  extension/
    controller.nim          NimLookPreviewController (runtime-built class)
    extmain.nim             extension entry point (NSExtensionMain)
  app/main.nim              host application window and actions
nimpacker/
  meta.nims                 NimPacker metadata: UTTypes, document types, extension
  extension-info.plist      extension Info.plist template
  post_build.nims           codesign hook (extension first, then app)
resources/NimLookPreview.entitlements
scripts/                    build.sh, package.sh, install.sh, uninstall.sh, test.sh
tests/                      unit tests and fixtures
tools/render_preview.nim    off-screen render harness (development only)
docs/architecture.md        architecture and design decisions
docs/limitations.md         filename association findings and other limits
```

## Documentation

- [docs/architecture.md](docs/architecture.md) — architecture, Nim/native
  boundary, extension lifecycle, packaging and signing.
- [docs/limitations.md](docs/limitations.md) — the `nimble.paths` filename
  association in detail, encodings, size limits and other constraints.
