# NimLook architecture

NimLook is a Quick Look **preview** extension (not a Thumbnail extension and not
a Finder Quick Action) packaged inside a small host application. Everything
that reads, decodes, parses or formats a file is Nim. The macOS integration is
also Nim: it talks to Foundation, AppKit and QuickLookUI through the
Objective-C runtime using the bindings in the `darwin` Nim package. No Swift
or Objective-C source file is compiled into the product, and no bridging layer
exists.

## Layers

```
┌──────────────────────────────────────────────────────────────────────────┐
│ Finder / Quick Look panel                                                │
│   Space on a supported file → pkd → NimLookPreview.appex                 │
└───────────────────────────────┬──────────────────────────────────────────┘
                                │ NSExtensionMain (Foundation)
┌───────────────────────────────▼──────────────────────────────────────────┐
│ extension/controller.nim   NimLookPreviewController (runtime-built class)│
│   preparePreviewOfFileAtURL:completionHandler:                           │
│       path ──► core/preview.loadPreview ──► ui/document.buildDocument    │
│                    (Nim, no AppKit)           (Nim, no AppKit)           │
│       StyledText ──► native/attributed ──► native/textview.applyDocument │
└───────────────┬─────────────────────────────────┬────────────────────────┘
                │ pure Nim                        │ objc_msgSend
┌───────────────▼──────────────────────────────┐ ┌▼────────────────────────┐
│ core/  detect, textdecode, lexer, paths,     │ │ Foundation, AppKit,     │
│        preview        (platform-neutral)     │ │ QuickLookUI (system)    │
│ ui/    styledtext, document (platform-neutral)│ └─────────────────────────┘
└──────────────────────────────────────────────┘
```

The core and `ui` packages import no Darwin module and are unit-tested on the
host without AppKit. `native/` is the only place that knows about Objective-C.
`extension/` and `app/` are the two entry points.

## Source map

| File | Responsibility |
|---|---|
| `src/nimlook/core/types.nim` | `FileKind`, `TokenKind`, `HighlightSpan`, `PathEntry`, `Preview`, decode result types |
| `src/nimlook/core/detect.nim` | `kindForFileName`: exact `nimble.paths` name first, then `.nimble` / `.nims` extension (case-insensitive) |
| `src/nimlook/core/textdecode.nim` | Strict UTF-8 validation (rejects overlong forms, surrogates, out-of-range and truncated sequences), UTF-16 LE/BE with BOM including surrogate pairs, NUL detection, newline normalisation (CRLF/CR → LF), BOM removal |
| `src/nimlook/core/lexer.nim` | Single-pass tolerant Nim/NimScript tokenizer: keywords, type names, doc/line/nested block comments, normal/triple/raw strings, char literals, numbers, pragmas, backtick identifiers, operators. Emits sorted, non-overlapping spans and always terminates |
| `src/nimlook/core/paths.nim` | Parses `nimble.paths` line by line into `--noNimblePath`, `--path:"..."` (with Nim string unescaping) and `peOther` entries with 1-based line numbers |
| `src/nimlook/core/preview.nim` | Bounded file read (`readPrefix`), truncation-boundary trimming, preview assembly (`makePreview`), error previews (`loadPreview`) |
| `src/nimlook/ui/styledtext.nim` | Platform-neutral `StyleId` enum and `StyledText` (text, style runs, spacing) |
| `src/nimlook/ui/document.nim` | Turns a `Preview` into a `StyledText`: highlighted source, structured `nimble.paths` + verbatim original, empty/error messages, truncation notice |
| `src/nimlook/native/objc.nim` | Objective-C runtime and `objc_msgSend` wrappers, block invocation, framework linkage |
| `src/nimlook/native/attributed.nim` | Style table (font, weight, colour), UTF-8→UTF-16 offset mapping, `NSAttributedString` construction |
| `src/nimlook/native/textview.nim` | `NSScrollView` + non-editable `NSTextView`, width fitting, height synchronisation, scroll-to-top |
| `src/nimlook/extension/controller.nim` | Defines `NimLookPreviewController` at runtime and implements its three methods |
| `src/nimlook/extension/extmain.nim` | Extension executable entry: registers the class, calls `NSExtensionMain` |
| `src/nimlook/app/main.nim` | Host app window: short explanation, *Open Extensions Settings*, *Quit NimLook* |
| `tools/render_preview.nim` | Development harness rendering PNGs of the controller output (not in the bundle) |

## Nim to macOS boundary

### What `darwin` provides and what NimLook adds

`darwin` 0.2.4 provides the Objective-C runtime bindings
(`darwin/objc/runtime`: `objc_getClass`, `sel_registerName`, `objc_msgSend`,
`class_addMethod`, `objc_allocateClassPair`, …; `darwin/objc/blocks`), plus
Foundation/CoreGraphics geometry (`NSRect`, `NSMakeRect`, `NSRange`). It does
**not** provide typed wrappers for AppKit views, Quick Look protocols or
UniformTypeIdentifiers.

NimLook therefore keeps `native/objc.nim` small and explicit: a typed Nim proc
for each distinct `objc_msgSend` signature it uses (`sendId0/1/2/3`,
`sendIdRect…`, `voidId`, `voidBool`, `sendRect0`, `sendBoolId`, block
invocation, class creation). Each proc casts `objc_msgSend` to a `cdecl` proc
type with the exact argument and result types. Method names are passed through
`sel_registerName` via a small cache. There is no generic dynamic dispatch
layer and no reflection.

Two ABI details are handled explicitly:

- **Struct returns.** `NSRect` is larger than 16 bytes, so on x86_64 it must be
  returned through `objc_msgSend_stret`. The `stret` variants are used only on
  non-arm64 builds. `darwin` declares `objc_msgSend_stret` as a `varargs`
  symbol, so `objc.nim` reuses that symbol through a cast proc type rather
  than redeclaring it (which would conflict).
- **UTF-16 ranges.** `NSAttributedString` ranges count UTF-16 code units while
  Nim strings are UTF-8 bytes. `attributed.utf16Offsets` maps every run
  boundary once; characters outside the BMP count as two units.

Framework linkage is declared in `objc.nim`:
`-framework Foundation -framework AppKit -framework QuickLookUI`. Linking
QuickLookUI is required for a non-obvious reason: the
`QLPreviewingController` protocol is registered in the process only when
QuickLookUI is loaded. Without it `objc_getProtocol("QLPreviewingController")`
returns null and Quick Look's runtime check on the principal class crashes.
`registerPreviewController` verifies the protocol exists and raises if not,
so a linking regression fails loudly at load instead of producing a blank
panel.

### The principal class

Quick Look reads `NSExtensionPrincipalClass` from the extension's
`Info.plist` and instantiates that class. There is no compiled class with that
name; `controller.registerPreviewController` creates it before handing
control to Foundation:

1. `objc_allocateClassPair` with superclass `NSViewController`.
2. `class_addProtocol` for `QLPreviewingController`.
3. `class_addMethod` for:
   - `loadView` (`v16@0:8`)
   - `viewDidLayout` (`v16@0:8`)
   - `preparePreviewOfFileAtURL:completionHandler:` (`v32@0:8@16@?24`)
4. `objc_registerClassPair`.

The method bodies are ordinary Nim `cdecl` procs. Inside them `self` and
arguments are opaque `ID` handles passed to the helpers in `objc.nim`.

`extmain.nim` then calls `NSExtensionMain(argc, argv)`, exported by
Foundation, with the process arguments. `NSExtensionMain` is not declared in
the public SDK headers but is the documented-by-existence entry point that
extension executables use; its presence was verified in the linked binary and
by running the extension. Foundation reads the `NSExtension` dictionary,
instantiates the principal class and drives the request loop.

### Extension requests

The extension declares `NSExtensionPointIdentifier = com.apple.quicklook.preview`,
`QLIsDataBasedPreview = false`, `QLSupportsSearchableItems = false` and
`QLSupportedContentTypes = [com.nimlook.nimble, com.nimlook.nims, com.nimlook.nimble-paths]`.
It is a **view-based** preview: Quick Look embeds the controller's `view` in
its panel and asks for the content through the file URL.

- `loadView` creates the scroll view/text view hierarchy once.
- `preparePreviewOfFileAtURL:completionHandler:` runs on the main thread with
  the previewed file's URL and an `NSError *` completion block. It converts
  the URL to a path, runs `loadPreview` → `buildDocument` → optional
  truncation notice, applies the document to the text view, and always calls
  the completion block (with `nil`; failures are rendered inside the view, so
  the panel still explains what went wrong). `CatchableError` is caught at
  this boundary only; unexpected defects are not swallowed.
- `viewDidLayout` re-fits the text: it recalculates the view's height from the
  laid-out text container whenever Quick Look resizes the panel.

### Rendering

The preview surface is one non-editable, selectable `NSTextView` inside an
`NSScrollView`, with a width-tracking text container, custom line fragment
padding, no background drawing of its own, and a fixed-width monospaced font
for source. Text is soft-wrapped at the panel width, so long lines stay
readable in a narrow Quick Look window without horizontal scrolling;
indentation is preserved (tabs are expanded through the paragraph style's tab
interval, spaces are untouched).

`ui/document.nim` produces a list of `(start, stop, StyleId)` runs. `native/attributed.nim` maps every `StyleId`
to a font and colour once:

- Fonts: `NSFont monospacedSystemFontOfSize:weight:` for code and paths, and
  `systemFontOfSize:weight:` for prose and headings.
- Colours: dynamic semantic `NSColor` class properties (`labelColor`,
  `secondaryLabelColor`, `textBackgroundColor`, `systemPinkColor`,
  `systemPurpleColor`, `systemRedColor`, `systemBlueColor`,
  `systemGreenColor`, `systemOrangeColor`). These resolve against the current
  appearance, so light and dark mode and the system "larger text" setting are
  followed without custom colour handling.
- Paragraph style: line spacing, paragraph spacing and the tab interval,
  computed from the monospaced font's `maximumAdvancement`.

Runs are attached to the `NSMutableAttributedString` with
`NSFontAttributeName`, `NSForegroundColorAttributeName` and
`NSParagraphStyleAttributeName`; the base font, colour and paragraph style
cover the whole string first so there are no unstyled gaps. `fitDocument`
then forces layout (`ensureLayoutForTextContainer:`), reads
`usedRectForTextContainer:` and sets the view height to the larger of the
clip view height and the text height, so the scroll view scrolls smoothly to
the end and the Controller's `viewDidLayout` keeps it correct while the
panel resizes.

## Preview core behaviour

`loadPreview(path)` is the single entry point used by the extension and by
the tests. It never throws for file problems; every failure becomes an error
preview with a title and an explanation:

| Situation | Preview |
|---|---|
| File name not `nimble.paths`, `.nimble` or `.nims` | **Unsupported file** |
| `open`/`read`/`fstat` failure, non-regular file (directory, FIFO) | **Cannot read file** with the OS message |
| NUL byte in the decoded region | **Binary file** with the byte offset |
| Invalid UTF-8 | **Unsupported text encoding** with the offending byte (hex) and offset |
| UTF-16 BOM but malformed UTF-16 | **Unsupported text encoding** with the offset |
| Empty after decoding | **Empty file** |
| Otherwise | Ready preview |

Reading is bounded: `readPrefix` reads at most `MaxPreviewBytes + 1` bytes
(512 KiB + 1) in 64 KiB chunks into a capacity-limited string, using
`open`/`fstat`/`read` directly. If the file is longer, the data is cut at
exactly 512 KiB and `truncated` is set. Because a cut can land inside a
character, `trimIncompleteTail` drops a partial UTF-8 trailing sequence or a
dangling UTF-16 byte/high surrogate before decoding. The preview then
carries `bytesShown` and `bytesTotal`, and the document builder prepends
"Preview truncated — showing the first X of Y" as a highlighted notice. Only
the prefix is ever decoded, lexed or allocated, so preview time and memory
are bounded regardless of file size.

Code previews (`.nimble`, `.nims`) are lexed with the tolerant lexer; its
spans are merged into the base monospaced text. Unrecognised bytes or
truncated constructs simply fall back to the base style — the lexer has no
error path and consumes input monotonically.

`nimble.paths` previews show three sections: **PACKAGE SEARCH PATHS**
(numbered `--path` values in file order), **CONFIGURATION** (`--noNimblePath`),
and **OTHER LINES** (line number + original text for anything the parser
does not recognise, including malformed `--path:` lines), followed by the
**ORIGINAL FILE** verbatim. Nothing is resolved, validated or rewritten; the
structured view is derived from the same decoded string that is shown
verbatim.

## Host application

The host app exists so macOS has an application bundle from which to discover
the extension. It is a regular activation-policy app with one window:
the same text surface showing what NimLook previews, a note about the
`nimble.paths` behaviour, the activation steps, and two buttons: *Open
Extensions Settings* (opens the Quick Look pane of System Settings via
`x-apple.systempreferences:com.apple.ExtensionsPreferences`) and *Quit
NimLook*. Its Objective-C target class is created at runtime the same way as
the extension's.

## Packaging

`nimpacker build --target:macos --release --arch:universal --icon:assets/logo.png`
does the assembly, driven by `nimpacker/meta.nims`:

1. NimPacker reads `meta.nims` and renders the app's `Info.plist`: bundle
   identifier `com.nimlook.NimLook`, minimum macOS 13.0, developer-tools
   category, `UTExportedTypeDeclarations` for `com.nimlook.nimble`,
   `com.nimlook.nims` and `com.nimlook.nimble-paths`, and
   `CFBundleDocumentTypes` for `.nimble` and `.nims`. The app declares itself
   a Viewer for those two types only; `.paths` is deliberately not claimed
   (see `docs/limitations.md`).
2. It builds the host binary from the `bin` entry in `nimlook.nimble`
   (`nimlook`), and each extension in `extensions` from its `source`, with
   its own identifier, executable name, minimum system version and
   `Info.plist` template.
3. **Embedding location.** NimPacker's default extension location is not a
   valid plug-in location for Quick Look. `meta.nims` overrides
   `embedPath` to `Contents/PlugIns/NimLookPreview.appex`, where macOS
   discovers app extensions nested in an app.
4. **Universal builds.** NimPacker builds each architecture by calling
   `nim … --cpu:amd64` / `--cpu:arm64` on the host. On an Apple Silicon host
   Nim did not pass an `-arch` flag to clang for the amd64 invocation, so the
   "amd64" slice was actually compiled for arm64 and linking failed. The same
   applies in reverse on an Intel host. `config.nims` adds the matching
   `-arch x86_64` or `-arch arm64` to C and linker flags for the active Nim
   target, producing true `arm64` + `x86_64` universal executables for both
   the app and the extension on either host architecture.
5. **Signing.** NimPacker does not sign. It runs
   `nimpacker/post_build.nims` after assembling the bundle. The hook signs
   the nested `.appex` first with its entitlements
   (`resources/NimLookPreview.entitlements`: App Sandbox and read-only
   user-selected file access) and hardened runtime, then signs the outer app
   (hardened runtime, timestamp when a real identity is used), then verifies
   with `codesign --verify --deep --strict`. Signing order matters: the
   outer signature seals the nested code, so the extension cannot be signed
   after the app. `--deep` is used only for verification, never for signing.

`scripts/package.sh` runs the same build with `nimpacker pack`, which after
the post-build hook hands the signed bundle to `create-dmg` and writes
`dist/NimLook_universal.dmg` (with an `Applications` drop link and the volume
icon from `Contents/Resources/app.icns`). The CI workflow uses this script.

The built app is about 550 KB plus the generated `app.icns`. There is no
embedded framework, no interpreter runtime, and no other resources beyond the
two `Info.plist` files and the icon.

## Installation and registration

LaunchServices discovers Quick Look extensions inside applications it knows
about. Copying the bundle to `/Applications` and re-registering it is the
reliable path; `~/Applications` was not picked up by `pkd` in development.
`scripts/install.sh` performs: signature verification, copy, `lsregister -f -R -u`
and `lsregister -f`, restart of `pkd` (a per-user launch agent relaunched by
launchd), `pluginkit -a` for the `.appex`, then opens the app. `pkd`
rediscovers enabled preview extensions on restart; the user may still need
to enable NimLook under System Settings → Privacy & Security → Extensions →
Quick Look, which is what the host app instructs.

## Security posture

- The extension is sandboxed (`com.apple.security.app-sandbox`) with only
  `com.apple.security.files.user-selected.read-only`; no network entitlement
  is requested.
- Files are opened `O_RDONLY`; nothing is written, renamed or created. The
  previewed path comes from the URL Quick Look hands to the extension; the
  code does not enumerate directories.
- No file content is ever interpreted as code: `.nimble` and `.nims` are
  tokenised as text by a lexer that only classifies spans; no parser runs
  macros, `gorge`, `exec`, or reads imports. `nimble.paths` is parsed line by
  line.
- No network APIs are called or linked beyond what AppKit/Foundation pull in.
  No telemetry, logging of file content, or analytics exists.
- Malformed input is bounded by the 512 KiB read cap and the total lexer and
  parsers; tests include deterministic fuzzing of the lexer.
- Errors are narrow (`OSError`, `IOError` at the file boundary;
  `CatchableError` at the Objective-C callback boundary). Missing linking
  prerequisites raise immediately instead of falling back.
