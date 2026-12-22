## Unit tests for the platform-neutral preview core.
## Run with: nim c -r --path:src tests/test_core.nim

import std/[os, options, strutils, sequtils]
import nimlook/core/[types, detect, textdecode, lexer, paths, preview]
import nimlook/ui/[styledtext, document]

var failures = 0
var checks = 0

template check(cond: bool; msg: string) =
  inc checks
  if not cond:
    inc failures
    echo "FAIL: ", msg, " (", instantiationInfo().filename, ":", instantiationInfo().line, ")"

template checkEq(a, b: untyped; msg: string) =
  inc checks
  if a != b:
    inc failures
    echo "FAIL: ", msg, ": got ", repr(a), ", expected ", repr(b),
         " (", instantiationInfo().filename, ":", instantiationInfo().line, ")"

const Fixtures = currentSourcePath().parentDir / "fixtures"

# ---------------------------------------------------------------- detection
block detection:
  check kindForFileName("nimble.paths") == some(fkNimblePaths), "nimble.paths exact"
  check kindForFileName("/a/b/nimble.paths") == some(fkNimblePaths), "nimble.paths in dir"
  check kindForFileName("nimble.paths.bak") == none(FileKind), "nimble.paths.bak unsupported"
  check kindForFileName("other.paths") == none(FileKind), "other .paths unsupported"
  check kindForFileName("mypaths") == none(FileKind), "mypaths unsupported"
  check kindForFileName("widget.nimble") == some(fkNimble), ".nimble"
  check kindForFileName("script.NIMS") == some(fkNims), ".NIMS case-insensitive"
  check kindForFileName("archive.nimble.zip") == none(FileKind), "compound unsupported"
  check kindForFileName("nomble") == none(FileKind), "no extension unsupported"
  check kindForFileName("a/b/c/") == none(FileKind), "dir-like name unsupported"

# ---------------------------------------------------------------- decoding
block decoding:
  var r = decodeText("hello\nworld\n")
  checkEq(r.status, dsOk, "plain utf8 status")
  checkEq(r.text, "hello\nworld\n", "plain utf8 text")

  r = decodeText("\xEF\xBB\xBFhello")
  checkEq(r.status, dsOk, "utf8 bom status")
  checkEq(r.text, "hello", "utf8 bom stripped")

  r = decodeText("a\r\nb\rc\n")
  checkEq(r.text, "a\nb\nc\n", "line endings normalized")

  r = decodeText("héllo — 世界 😀")
  checkEq(r.status, dsOk, "multibyte valid")
  checkEq(r.text, "héllo — 世界 😀", "multibyte preserved")

  # Invalid sequences
  r = decodeText("abc\x80def")
  checkEq(r.status, dsInvalidUtf8, "lone continuation invalid")
  checkEq(r.errorOffset, 3, "lone continuation offset")
  checkEq(r.errorByte, 0x80, "lone continuation byte")

  r = decodeText("\xC0\xAF")
  checkEq(r.status, dsInvalidUtf8, "overlong invalid")
  checkEq(r.errorOffset, 0, "overlong offset")

  r = decodeText("\xED\xA0\x80")
  checkEq(r.status, dsInvalidUtf8, "utf8 surrogate invalid")
  checkEq(r.errorOffset, 0, "utf8 surrogate offset")

  r = decodeText("\xF4\x90\x80\x80")
  checkEq(r.status, dsInvalidUtf8, "out of range invalid")
  checkEq(r.errorOffset, 0, "out of range offset")

  r = decodeText("ok\xE2\x82")
  checkEq(r.status, dsInvalidUtf8, "truncated sequence invalid")
  checkEq(r.errorOffset, 2, "truncated sequence offset")

  r = decodeText("abc\x00def")
  checkEq(r.status, dsBinary, "NUL is binary")
  checkEq(r.errorOffset, 3, "NUL offset")

  # UTF-16
  r = decodeText("\xFF\xFEh\x00i\x00")
  checkEq(r.status, dsOk, "utf16le status")
  checkEq(r.text, "hi", "utf16le text")

  r = decodeText("\xFE\xFF\x00h\x00i")
  checkEq(r.status, dsOk, "utf16be status")
  checkEq(r.text, "hi", "utf16be text")

  r = decodeText("\xFF\xFE=\xD8\x00\xDE") # U+1F600
  checkEq(r.status, dsOk, "utf16le surrogate pair status")
  checkEq(r.text, "😀", "utf16le surrogate pair text")

  r = decodeText("\xFF\xFE\x00\xD8")
  checkEq(r.status, dsInvalidUtf16, "utf16 lone high surrogate")
  checkEq(r.errorOffset, 2, "utf16 lone high offset")

  r = decodeText("\xFF\xFE\x00\xDC")
  checkEq(r.status, dsInvalidUtf16, "utf16 lone low surrogate")

  r = decodeText("\xFF\xFEh")
  checkEq(r.status, dsInvalidUtf16, "utf16 odd length")
  checkEq(r.errorOffset, 2, "utf16 odd length offset")

  r = decodeText("\xEF\xBB\xBF")
  checkEq(r.status, dsOk, "bom only status")
  checkEq(r.text, "", "bom only empty")
  checkEq(decodeText("").status, dsOk, "empty ok")
  checkEq(decodeText("").text, "", "empty text")

# ---------------------------------------------------------------- lexer
proc spansByKind(text: string; kind: TokenKind): seq[string] =
  for sp in lexNim(text):
    if sp.kind == kind:
      result.add text[sp.start ..< sp.stop]

block lexerBasics:
  let q3 = "\"\"\""
  let src = """
import std/strutils

proc add(a, b: int): int =
  ## Adds two numbers.
  result = a + b   # inline comment

let message = "hello\nworld"
let raw = r"c:\temp\file"
let multi = """ & q3 & """triple "quoted" text""" & q3 & """
let pattern = re"\d+"
let count = 1_000'u32
let hex = 0xFF
let ratio = 1.5e-3
let letter = 'x'
{.push checks: off.}
#[ block #[ nested ]# comment ]#
"""
  let spans = lexNim(src)
  check spans.len > 10, "lexer produces spans"
  # ordering, non-overlap, bounds
  var prevStop = 0
  for sp in spans:
    check sp.start >= prevStop, "spans sorted and non-overlapping"
    check sp.stop <= src.len, "span within bounds"
    check sp.stop > sp.start, "span non-empty"
    check sp.kind != tkPlain, "no plain spans emitted"
    prevStop = sp.stop
  checkEq(spansByKind(src, tkKeyword), @["import", "proc", "let", "let", "let", "let", "let", "let", "let", "let"],
          "keyword classification")
  check "int" in spansByKind(src, tkType), "builtin type classification"
  check "strutils" notin spansByKind(src, tkKeyword), "module name is plain"
  # strings
  let strings = spansByKind(src, tkString)
  check "## Adds two numbers." notin strings, "doc comment not a string"
  check "\"hello\\nworld\"" in strings, "escaped string"
  check "r\"c:\\temp\\file\"" in strings, "raw string"
  check strings.anyIt(it.startsWith("\"\"\"triple")), "triple string span"
  check "re\"\\d+\"" in strings, "generalized raw string"
  check "'x'" in strings, "char literal"
  # numbers
  let nums = spansByKind(src, tkNumber)
  for expected in ["1_000'u32", "0xFF", "1.5e-3"]:
    check expected in nums, "number literal: " & expected
  # comments
  let comments = spansByKind(src, tkComment)
  check "## Adds two numbers." in comments, "doc comment token"
  check "# inline comment" in comments, "line comment token"
  check "#[ block #[ nested ]# comment ]#" in comments, "nested block comment token"
  # pragma
  check "{.push checks: off.}" in spansByKind(src, tkPragma), "pragma token"
  # operators
  check "+" in spansByKind(src, tkOperator), "operator token"
  # identifiers with keyword prefixes are not keywords
  checkEq(lexNim("procValue = 1"), @[HighlightSpan(start: 10, stop: 11, kind: tkOperator),
                                      HighlightSpan(start: 12, stop: 13, kind: tkNumber)],
          "identifier procValue is plain")
  checkEq(spansByKind("Proc result myproc proc", tkKeyword), @["proc"],
          "only exact lowercase keyword matches")

block lexerRobustness:
  # Unterminated constructs must terminate and stay in bounds.
  for src in ["\"unterminated", "\"\"\"unterminated", "r\"unterminated", "#[ unterminated",
              "##[ unterminated", "{. unterminated", "'", "'\\", "let x = `unterminated",
              "0x", "1e", "\"\"\"\"", "\xFF\xFE\x80abc"]:
    let spans = lexNim(src)
    var prevStop = 0
    for sp in spans:
      check sp.start >= prevStop and sp.stop <= src.len and sp.stop > sp.start,
            "robust lexer span invariant for: " & repr(src)
      prevStop = sp.stop
  checkEq(spansByKind("let x = \"unterminated", tkString), @["\"unterminated"], "unterminated string to EOF")
  checkEq(spansByKind("#[ a #[ b ]# c", tkComment), @["#[ a #[ b ]# c"], "unterminated nested comment to EOF")
  checkEq(spansByKind("##[ doc block ]## x", tkComment), @["##[ doc block ]##"], "doc block comment")
  checkEq(spansByKind("0..10", tkNumber), @["0", "10"], "range dots are operators")
  checkEq(spansByKind("0..10", tkOperator), @[".."], "range operator")
  # deterministic fuzz: pseudo-random bytes, invariants must hold
  var state = 0x12345678'u32
  proc nextByte(): char =
    state = state * 1664525'u32 + 1013904223'u32
    const alphabet = "abcxyz019_\"'#[]{}().,;:+-*/=<>@$\\ \t\n\r"
    char(alphabet[int((state shr 16) mod uint32(alphabet.len))])
  for i in 0 ..< 400:
    var s = newString((i * 37) mod 300)
    for k in 0 ..< s.len: s[k] = nextByte()
    let spans = lexNim(s)
    var prevStop = 0
    for sp in spans:
      doAssert sp.start >= prevStop and sp.stop <= s.len and sp.stop > sp.start
      prevStop = sp.stop
  inc checks

# ---------------------------------------------------------------- paths
block pathsParser:
  let text = readFile(Fixtures / "nimble.paths")
  let entries = parseNimblePaths(text)
  checkEq(entries.len, 4, "fixture entry count")
  checkEq(entries[0].kind, peNoNimblePath, "first is --noNimblePath")
  checkEq(entries[0].line, 1, "line numbers are 1-based")
  checkEq(entries[1].kind, pePath, "second is path")
  checkEq(entries[1].value, "/Users/ada/projects/widget/src", "path unquoted")
  checkEq(entries[2].value, "/Users/ada/projects/shared libs/checksums/src", "path with spaces")
  checkEq(entries[3].value, "../vendor/nimcrypto", "relative path")

  let weird = parseNimblePaths(readFile(Fixtures / "nimble.paths.weird"))
  let kinds = weird.mapIt(it.kind)
  checkEq(kinds, @[peComment, peNoNimblePath, pePath, pePath, pePath, peComment, peOther, peOther, peOther],
          "weird fixture kinds")
  checkEq(weird[2].value, "/very/long/path/that/keeps/going/and/going/until/it/almost/certainly/wraps/past/the/right/edge/of/a/quick/look/panel/src", "long path")
  checkEq(weird[3].value, "/Users/ada/projects/quoted \"name\"/src", "escaped quote")
  checkEq(weird[4].value, "/Users/ada/projects/back\\slash/src", "escaped backslash")
  checkEq(weird[6].value, "--nimblePath:\"/legacy/paths\"", "other directive kept")
  checkEq(weird[7].value, "this line is not a directive", "unknown line kept")
  checkEq(weird[7].line, 9, "unknown line number")
  checkEq(weird[8].value, "--path:", "empty --path is other")

  checkEq(parseNimblePaths("").len, 0, "empty text")
  checkEq(parseNimblePaths("\n\n  \n").len, 0, "blank lines skipped")
  let p = parseNimblePaths("--path:/unquoted/path\n--path:  \"/padded/path\"  \n")
  checkEq(p.len, 2, "unquoted and padded paths")
  checkEq(p[0].value, "/unquoted/path", "unquoted path value")
  check("padded" in p[1].value or p[1].kind == peOther, "padded quoted path handled")
  let malformed = parseNimblePaths("--path:\"unterminated\n")
  checkEq(malformed.len, 1, "malformed line retained")
  checkEq(malformed[0].kind, peOther, "malformed quoted path classified other")

# ---------------------------------------------------------------- preview
block previewAssembly:
  let nimble = loadPreview(Fixtures / "demo.nimble")
  checkEq(nimble.status, psReady, "nimble ready")
  checkEq(nimble.kind, fkNimble, "nimble kind")
  check nimble.spans.len > 0, "nimble has spans"
  check not nimble.truncated, "nimble not truncated"

  let nims = loadPreview(Fixtures / "demo.nims")
  checkEq(nims.status, psReady, "nims ready")
  checkEq(nims.kind, fkNims, "nims kind")

  let pathsPreview = loadPreview(Fixtures / "nimble.paths")
  checkEq(pathsPreview.status, psReady, "paths ready")
  checkEq(pathsPreview.kind, fkNimblePaths, "paths kind")
  checkEq(pathsPreview.entries.len, 4, "paths entries")
  checkEq(pathsPreview.spans.len, 0, "paths has no code spans")

  # A file named nimble.paths with unsupported content is still parsed as text.
  let weird = loadPreview(Fixtures / "nimble.paths.weird")
  checkEq(weird.kind, fkUnknown, "weird .weird is unsupported")
  checkEq(weird.status, psError, "unsupported extension error")

  # Unsupported name passed directly
  let p2 = makePreview("/tmp/other.paths", "--path:/x\n", 11, false)
  checkEq(p2.status, psError, "other.paths unsupported")
  checkEq(p2.errorTitle, "Unsupported file", "unsupported title")

  # Empty
  let empty = makePreview("/tmp/empty.nimble", "", 0, false)
  checkEq(empty.status, psEmpty, "empty status")
  checkEq(empty.kind, fkNimble, "empty keeps kind")
  let bomOnly = makePreview("/tmp/bom.nims", "\xEF\xBB\xBF", 3, false)
  checkEq(bomOnly.status, psEmpty, "bom only empty")

  # Binary / invalid UTF-8 errors
  let binary = makePreview("/tmp/a.nimble", "abc\x00def", 7, false)
  checkEq(binary.status, psError, "binary error")
  checkEq(binary.errorTitle, "Binary file", "binary title")
  check "offset 3" in binary.errorDetail, "binary detail has offset"
  let invalid = makePreview("/tmp/a.nims", "abc\x80def", 7, false)
  checkEq(invalid.status, psError, "invalid utf8 error")
  checkEq(invalid.errorTitle, "Unsupported text encoding", "invalid utf8 title")
  check "0x80" in invalid.errorDetail, "invalid utf8 detail byte"
  check "offset 3" in invalid.errorDetail, "invalid utf8 detail offset"

  # UTF-16 preview
  let u16 = makePreview("/tmp/u16.nimble", "\xFF\xFEp\x00r\x00o\x00c\x00", 8, false)
  checkEq(u16.status, psReady, "utf16 preview ready")
  checkEq(u16.text, "proc", "utf16 preview text")

  # Missing file
  let missing = loadPreview(Fixtures / "does-not-exist.nimble")
  checkEq(missing.status, psError, "missing file error")
  checkEq(missing.errorTitle, "Cannot read file", "missing file title")
  check missing.errorDetail.len > 0, "missing file detail"

  # Directory
  let dir = loadPreview(Fixtures)
  checkEq(dir.status, psError, "directory is not a regular file")

  # Truncation: 2-byte chars so the cut lands in the middle of a character
  let tmp = getTempDir() / "nimlook_test_trunc.nims"
  writeFile(tmp, repeat("é", 400_000)) # 800,000 bytes, 512KB cut at odd byte
  let big = loadPreview(tmp, maxBytes = 512 * 1024)
  checkEq(big.status, psReady, "truncated preview is valid text")
  check big.truncated, "truncated flag set"
  checkEq(big.bytesShown, 512 * 1024, "bytesShown equals cap")
  checkEq(big.bytesTotal, 800_000'i64, "bytesTotal is full size")
  checkEq(big.text.len, 512 * 1024, "decoded text drops dangling byte")
  check big.text.len > 0 and big.text.startsWith("é"), "truncated text decodes multibyte"
  removeFile(tmp)

  # UTF-16 truncation at odd boundary
  var u16big = "\xFF\xFE"
  for i in 0 ..< 300_000: u16big.add "a\x00"
  let tmp16 = getTempDir() / "nimlook_test_trunc16.nims"
  writeFile(tmp16, u16big)
  let big16 = loadPreview(tmp16, maxBytes = 5) # BOM + 1.5 units
  checkEq(big16.status, psReady, "utf16 truncated decodes")
  check big16.truncated, "utf16 truncated flag"
  checkEq(big16.text, "a", "utf16 odd unit dropped")
  removeFile(tmp16)

  # Small cap that hits exactly a character boundary
  let tmp2 = getTempDir() / "nimlook_test_trunc2.nimble"
  writeFile(tmp2, "abcdef")
  let exact = loadPreview(tmp2, maxBytes = 4)
  check exact.truncated, "exact cap truncated"
  checkEq(exact.text, "abcd", "exact cap text")
  let exact2 = loadPreview(tmp2, maxBytes = 6)
  check not exact2.truncated, "full file not truncated"
  removeFile(tmp2)

# ---------------------------------------------------------------- documents
block documents:
  let nimble = loadPreview(Fixtures / "demo.nimble")
  let code = codeDocument(nimble)
  checkEq(code.text, nimble.text, "code document preserves text")
  checkEq(code.baseStyle, stMono, "code base style")
  check code.tabbed, "code tabs enabled"
  var prevStop = 0
  for run in code.runs:
    check run.start >= prevStop and run.stop <= code.text.len and run.stop > run.start,
          "code run invariant"
    check run.style != stMono, "no redundant base runs"
    prevStop = run.stop
  check code.runs.anyIt(it.style == stKeyword), "keyword run present"
  check code.runs.anyIt(it.style == stComment), "comment run present"
  check code.runs.anyIt(it.style == stString), "string run present"

  let pathsDoc = buildDocument(loadPreview(Fixtures / "nimble.paths"))
  check pathsDoc.text.contains("PACKAGE SEARCH PATHS"), "paths section header"
  check pathsDoc.text.contains("/Users/ada/projects/widget/src"), "paths structured value"
  check pathsDoc.text.contains("CONFIGURATION"), "config section"
  check pathsDoc.text.contains("--noNimblePath"), "flag shown"
  check pathsDoc.text.contains("ORIGINAL FILE"), "original section"
  check pathsDoc.text.contains("--path:\"/Users/ada/projects/shared libs/checksums/src\""), "original contents preserved"
  check not pathsDoc.text.contains("OTHER LINES"), "no other section for clean file"
  check pathsDoc.runs.anyIt(it.style == stSection), "section style run"

  let weirdDoc = buildDocument(loadPreview(Fixtures / "nimble.paths.weird"))
  # .weird is not nimble.paths, so build one manually from the parsed content
  let weirdPreview = Preview(status: psReady, kind: fkNimblePaths, fileName: "nimble.paths",
                             text: readFile(Fixtures / "nimble.paths.weird"),
                             entries: parseNimblePaths(readFile(Fixtures / "nimble.paths.weird")))
  let wd = buildDocument(weirdPreview)
  check wd.text.contains("OTHER LINES"), "other lines section"
  check wd.text.contains("line 8"), "other line number shown"
  check wd.text.contains("this line is not a directive"), "other line kept"
  check wd.text.contains("quoted \"name\""), "unescaped quote in structured path"
  check weirdDoc.text.contains("Unsupported file"), "unsupported file doc"

  let emptyDoc = buildDocument(makePreview("/tmp/empty.nimble", "", 0, false))
  check emptyDoc.text.contains("Empty file"), "empty doc title"
  check emptyDoc.text.contains("empty.nimble"), "empty doc names file"

  let errDoc = buildDocument(makePreview("/tmp/a.nimble", "abc\x00", 4, false))
  check errDoc.text.contains("Binary file"), "error doc title"
  check errDoc.text.contains("offset 3"), "error doc detail"

  let pathsNoEntries = buildDocument(Preview(status: psReady, kind: fkNimblePaths,
                                             fileName: "nimble.paths", text: "# only a comment\n",
                                             entries: parseNimblePaths("# only a comment")))
  check pathsNoEntries.text.contains("No package search paths are configured."), "zero paths message"

  let truncBanner = truncationBanner(Preview(truncated: true, bytesShown: 512 * 1024, bytesTotal: 13_000_000))
  check truncBanner.contains("512.0 KB"), "banner shown size"
  check truncBanner.contains("12.4 MB"), "banner total size"
  checkEq(truncationBanner(Preview(truncated: false)), "", "no banner when complete")

  # Notice insertion keeps the original text as a suffix and shifts all runs.
  let noted = withNotice(code, truncBanner)
  check noted.text.startsWith(truncBanner & "\n\n"), "notice text prefix"
  check noted.text.endsWith(code.text), "notice keeps original text"
  checkEq(noted.text.len, truncBanner.len + 2 + code.text.len, "notice length")
  checkEq(noted.runs[0].style, stNotice, "notice run style")
  checkEq(noted.runs[0].start, 0, "notice run start")
  checkEq(noted.runs[0].stop, truncBanner.len + 1, "notice run stop")
  checkEq(noted.runs.len, code.runs.len + 1, "notice adds one run")
  for i, run in code.runs:
    checkEq(noted.runs[i + 1].start, run.start + truncBanner.len + 2, "shifted run start")
    checkEq(noted.runs[i + 1].stop, run.stop + truncBanner.len + 2, "shifted run stop")
    checkEq(noted.runs[i + 1].style, run.style, "shifted run style")
  var prev = 0
  for run in noted.runs:
    check run.start >= prev and run.stop <= noted.text.len and run.stop > run.start,
          "noted run invariant"
    prev = run.stop
  checkEq(withNotice(code, "").text, code.text, "empty notice leaves document")
  checkEq(withNotice(code, "").runs.len, code.runs.len, "empty notice leaves runs")

echo ""
if failures == 0:
  echo "OK: ", checks, " checks passed"
else:
  echo "FAILED: ", failures, " of ", checks, " checks failed"
  quit(1)
