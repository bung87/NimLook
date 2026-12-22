# NimLook limitations

This document records what NimLook does not do, and the evidence behind the
one limitation that shapes its design: matching the exact filename
`nimble.paths`.

## 1. `nimble.paths` is a filename, not an extension

Quick Look and LaunchServices decide which previewer handles a file from its
**type**, and a file's type is derived from its *last* filename extension. The
requirement — preview a file named exactly `nimble.paths`, and only that name —
cannot be expressed to macOS. NimLook therefore declares a `.paths` type and
checks the exact name itself. This is the reliable alternative; its cost is
that other `.paths` files also reach NimLook, which then declines them
explicitly.

### What was tested

The behaviour below was verified on macOS with a probe app exporting test type
declarations and querying LaunchServices/UTType for file names and URL types:

| Declaration tried | Result |
|---|---|
| `UTTypeTagSpecification` with `public.filename-extension = ["nimble.paths"]` | **Does not match.** `nimble.paths` is not assigned the type; `nimble.paths` is treated as a file with extension `paths`. LaunchServices compares only the part after the final dot. |
| A filename-pattern tag (`public.filename-pattern`) | **Ignored.** There is no public `UTTagClass` constant for filename patterns in the SDK, and LaunchServices does not honour a declaration under that key. |
| `public.filename-extension = ["paths"]` | **Matches** `nimble.paths`, `other.paths`, `a.nimble.paths` — anything ending in `.paths` — identically. |

None of these combinations distinguishes `nimble.paths` from another
`.paths` file. Uniform Type Identifiers have no exact-filename tag class, and
Quick Look selects extensions by the content types declared in
`QLSupportedContentTypes`, which resolve the same way. A Quick Look extension
cannot run inside Finder for a filename, so neither Finder Sync nor anything
else in the supported extension points can intercept the association either.

### What NimLook does instead

1. The app exports `com.nimlook.nimble-paths` with the single tag
   `public.filename-extension = ["paths"]`, conforming to
   `public.plain-text`.
2. The Quick Look extension lists `com.nimlook.nimble-paths` in
   `QLSupportedContentTypes`, alongside `com.nimlook.nimble` and
   `com.nimlook.nims`. This is what makes Quick Look route `nimble.paths` to
   NimLook.
3. On every request, `core/detect.nim` (`kindForFileName`) checks the file's
   base name first. Only exactly `nimble.paths` is treated as a paths file.
   Any other `.paths` file produces:

   > **Unsupported file** — NimLook previews .nimble, .nims and nimble.paths
   > files.

   It is never shown with the structured paths view, so NimLook does not
   pretend a `.paths` file is a Nimble paths file.

The exported type is *not* added to the host app's `CFBundleDocumentTypes`.
NimLook is a previewer, not an editor; claiming every `.paths` document as
something the app opens would be misleading and would put NimLook in "Open
With" menus for unrelated files. The type is exported only so Quick Look can
resolve it.

### Trade-offs and alternatives

- **Visible effect:** in Finder, files ending in `.paths` resolve to
  `com.nimlook.nimble-paths` (they are still plain text), and pressing Space on
  a non-Nimble `.paths` file shows the Quick Look panel with the unsupported
  message instead of the generic text preview. Files without the `.paths`
  extension are unaffected.
- **If strict non-interference matters more:** removing
  `com.nimlook.nimble-paths` from `QLSupportedContentTypes` and the exported
  types restores standard text preview for `.paths` files, at the cost of
  `nimble.paths` also falling back to the generic text preview — there is no
  way to keep `nimble.paths` and drop the others. That is the trade-off the
  current design chooses to accept.
- **Not used:** renaming files, symlinks, folder actions, `public.filename-pattern`
  (not a real tag class), or scripting Finder.

## 2. Text encoding

- **UTF-8** is supported with or without a byte order mark. Validation is
  strict: overlong sequences, encoded surrogates, code points above U+10FFFF
  and truncated sequences are rejected with the offending byte and offset.
- **UTF-16** is supported only with a BOM (LE `FF FE` or BE `FE FF`), including
  surrogate pairs.
- **Not supported:** UTF-16 without a BOM, UTF-32, and legacy single-byte
  encodings (Latin-1, MacRoman, GB 18030, Shift-JIS, …). Such files are either
  reported as invalid UTF-8 or shown as binary. Nim source is UTF-8, so this
  matches the ecosystem; the error message says what was found and where.
- **Binary files:** any NUL byte in the decoded region marks the file as
  binary. Line endings are normalised to LF for display (CRLF and lone CR);
  file size figures still refer to the bytes on disk.

## 3. Size

- Only the first 512 KiB (`MaxPreviewBytes`) are decoded, highlighted and
  displayed. Larger files are cut at exactly 512 KiB (never mid-character) and
  a notice shows the prefix size and the total. Highlighting and parsing never
  see more than that, so preview time is bounded.
- The total size shown in the notice comes from `fstat`; a file that changes
  while being read may report a slightly different total than its final size.
  No file locking is attempted.

## 4. What the preview does and does not analyse

- **Syntax highlighting is lexical only.** It distinguishes comments, strings,
  numbers, keywords, type names, operators and pragmas. It does not parse
  modules, resolve symbols, expand macros, or understand template/macro syntax
  beyond tokens. A NimScript shebang (`#!…`) is rendered as an ordinary
  comment.
- **`nimble.paths` is not interpreted.** Entries are shown exactly as written:
  paths are not resolved against the file's directory, checked for existence
  or deduplicated. Only `--noNimblePath` and `--path:"…"` are recognised;
  every other line, including a malformed `--path:` line, appears under
  *Other Lines* with its line number and is still present in *Original File*.
  Escapes inside quoted paths are decoded for the structured value, while the
  original section shows the file's literal text.
- **Nothing is executed.** `.nimble` files are not run, `.nims` scripts are not
  run, and no Nim compiler, Nimble or interpreter is invoked.

## 5. Preview UI scope

- Content preview only. NimLook is not a Thumbnail extension (it provides no
  Finder icon or preview image) and not a Finder Quick Action.
- The preview is a read-only, selectable text view: soft-wrapped at the panel
  width, vertically scrollable, with no horizontal scrolling and no editing.
  Very long single lines (for example a minified line longer than the panel)
  wrap. Text can be selected and copied; it cannot be changed.
- The preview relies on Quick Look's own panel chrome and toolbar buttons.
- The app icon is a simple generated placeholder (`assets/logo.png`); the
  `.nimble`/`.nims` document icons are still the system defaults.

## 6. Packaging and distribution

- **Signing** defaults to ad-hoc (`-`). Ad-hoc builds run on the machine that
  built them but are not accepted by Gatekeeper elsewhere. Set
  `NIMLOOK_SIGN_IDENTITY` to a Developer ID Application identity for
  distribution.
- **Notarization** is documented in the README but has not been executed here:
  it requires a Developer ID certificate and Apple ID/team credentials that are
  not available in this environment. The post-build hook already applies the
  prerequisites (hardened runtime and secure timestamp with a real identity).
- **DMG packaging** uses `scripts/package.sh` (`nimpacker pack` + `create-dmg`)
  and requires `brew install create-dmg`. The DMG is ad-hoc signed and
  therefore blocked by Gatekeeper on other machines until the user bypasses it
  or the app is signed with a Developer ID and notarized. Notarization can
  proceed from a zip of the `.app` as shown in the README.
- The `nimpacker` app-extension support used by `meta.nims` is on git `master`
  after the v0.2.9 tag; install NimPacker from that commit (as CI does).
- The host app's `CFBundleExecutable` is derived by NimPacker from the Nimble
  package name, so the package file is named `nimlook.nimble` (lowercase) to
  match `bin = @["nimlook"]`. Renaming it changes the expected binary name and
  breaks signing.

## 7. Registration behaviour observed on macOS

- The app must be in a location LaunchServices scans. Copying to
  `~/Applications` was not picked up by `pkd` during development; `/Applications`
  works and is what `install.sh` uses.
- After copying a new build over an old one, `pkd` can keep serving the cached
  copy until it is restarted. `install.sh` re-registers with `lsregister`,
  restarts `pkd` and registers the `.appex` with `pluginkit`.
- The extension may need to be enabled once in System Settings → Privacy &
  Security → Extensions → Quick Look.
- `qlmanage -p` and `pluginkit -m` did not work in the development shell
  (`sandbox initialization failed`, and `pluginkit -m` requires discovery
  entitlements). They are not needed for normal use.

## 8. What was and was not verified end to end

Verified with the installed, signed universal build through a real Quick Look
pipeline (`QLPreviewView` in a small test host, which asks `pkd` for the
registered preview extension and hosts its view): `.nimble`, `.nims`,
`nimble.paths`, unrelated `.paths` files, a >512 KiB file, empty and binary
files, light and dark appearances, and the x86_64 slice under Rosetta.

Not verified automatically: the physical Space keypress in Finder. Automating
Finder through Apple Events is blocked by TCC in this environment. The
`QLPreviewView` host exercises the same extension selection and preview
loading path that Finder's Space panel uses.
