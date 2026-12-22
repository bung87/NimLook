## Parser for Nimble's `nimble.paths` file.
##
## Nimble generates this file (see `updatePathsFile` in nimble.nim) as a Nim
## configuration snippet that project `config.nims` includes:
##
##   --noNimblePath
##   --path:"/absolute/path/to/dependency/src"
##
## Path values are written with Nim's `escape`, i.e. double quoted with
## backslash escapes. This parser never executes or includes the file; it
## only reads the lines and interprets the two directives Nimble emits.
## Every non-empty line is recorded so the preview can show unknown lines
## verbatim instead of hiding them.

import std/strutils
import ./types

proc unescapeNimString(s: string; startIdx: int; onClose: var int): (bool, string) =
  ## Parses a double-quoted Nim string literal beginning at `s[startIdx]`.
  ## Returns (ok, value) and sets `onClose` to the index just past the
  ## closing quote.
  if startIdx >= s.len or s[startIdx] != '"':
    return (false, "")
  var value = ""
  var i = startIdx + 1
  while i < s.len:
    let c = s[i]
    if c == '"':
      onClose = i + 1
      return (true, value)
    elif c == '\\':
      if i + 1 >= s.len:
        return (false, "")
      let e = s[i + 1]
      case e
      of '\\': value.add '\\'; i += 2
      of '"': value.add '"'; i += 2
      of '\'': value.add '\''; i += 2
      of 'n': value.add '\n'; i += 2
      of 'r': value.add '\r'; i += 2
      of 't': value.add '\t'; i += 2
      of 'a': value.add '\a'; i += 2
      of 'b': value.add '\b'; i += 2
      of 'e': value.add '\e'; i += 2
      of 'f': value.add '\f'; i += 2
      of 'v': value.add '\v'; i += 2
      of 'x':
        if i + 3 < s.len and s[i + 2] in HexDigits and s[i + 3] in HexDigits:
          let code = parseHexInt(s[i + 2 .. i + 3])
          value.add char(code and 0xFF)
          i += 4
        else:
          return (false, "")
      else:
        # Nim rejects unknown escapes; preserve the character for preview.
        value.add e
        i += 2
    else:
      value.add c
      inc i
  (false, "")

proc classifyLine(raw: string; lineNo: int): tuple[has: bool, entry: PathEntry] =
  let trimmed = raw.strip()
  if trimmed.len == 0:
    return (false, PathEntry())
  if trimmed.startsWith("#"):
    return (true, PathEntry(line: lineNo, kind: peComment, value: trimmed, raw: raw))
  if trimmed == "--noNimblePath":
    return (true, PathEntry(line: lineNo, kind: peNoNimblePath, value: trimmed, raw: raw))
  if trimmed.startsWith("--path:"):
    let rest = trimmed["--path:".len .. ^1].strip()
    if rest.len > 0 and rest[0] == '"':
      var closeIdx = 0
      let (ok, value) = unescapeNimString(rest, 0, closeIdx)
      if ok and rest[closeIdx .. ^1].strip().len == 0:
        return (true, PathEntry(line: lineNo, kind: pePath, value: value, raw: raw))
      # Malformed quoted path: keep it visible as an unrecognized line.
      return (true, PathEntry(line: lineNo, kind: peOther, value: trimmed, raw: raw))
    let value = rest.strip()
    if value.len > 0:
      return (true, PathEntry(line: lineNo, kind: pePath, value: value, raw: raw))
    return (true, PathEntry(line: lineNo, kind: peOther, value: trimmed, raw: raw))
  if trimmed.startsWith("--"):
    return (true, PathEntry(line: lineNo, kind: peOther, value: trimmed, raw: raw))
  (true, PathEntry(line: lineNo, kind: peOther, value: trimmed, raw: raw))

proc parseNimblePaths*(text: string): seq[PathEntry] =
  ## Parses normalized (`\n` line endings) nimble.paths text into entries.
  ## Blank lines are omitted. Line numbers are 1-based.
  result = @[]
  var lineNo = 0
  var start = 0
  while start <= text.len:
    var stop = start
    while stop < text.len and text[stop] != '\n':
      inc stop
    inc lineNo
    let raw = text[start ..< stop]
    let (has, entry) = classifyLine(raw, lineNo)
    if has:
      result.add entry
    if stop >= text.len:
      break
    start = stop + 1
