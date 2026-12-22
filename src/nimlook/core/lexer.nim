## Lightweight Nim / NimScript / Nimble lexer for syntax highlighting.
##
## This is intentionally not a parser: it classifies tokens in a single
## linear pass, tolerates malformed input, and always terminates. Spans are
## returned sorted and non-overlapping; plain text produces no spans.

import ./types

type
  Lexer = object
    text: string
    n: int

const
  IdentExtra = {'_'}
  Digits = {'0'..'9'}
  OpChars = {'+', '-', '*', '/', '\\', '<', '>', '=', '@', '$', '~', '&',
             '%', '!', '?', '^', '.', '|'}

proc isDigit(c: char): bool {.inline.} = c in Digits
proc isIdentStart(c: char): bool {.inline.} =
  c in {'a'..'z', 'A'..'Z', '_'} or ord(c) >= 0x80
proc isIdentChar(c: char): bool {.inline.} =
  c in {'a'..'z', 'A'..'Z', '0'..'9', '_'} or ord(c) >= 0x80

proc keywordKind(s: string): TokenKind =
  ## Nim keywords plus the built-in type names that are highlighted as types.
  ## Nim identifiers are case sensitive in their first character, so `Proc`
  ## is an identifier while `proc` is a keyword.
  case s
  of "addr", "and", "as", "asm", "atomic", "bind", "block", "break", "case",
     "cast", "concept", "const", "continue", "converter", "defer", "discard",
     "distinct", "div", "do", "elif", "else", "end", "enum", "except",
     "export", "finally", "for", "from", "func", "if", "import", "in",
     "include", "interface", "is", "isnot", "iterator", "let", "macro",
     "method", "mixin", "mod", "nil", "not", "notin", "object", "of", "or",
     "out", "proc", "ptr", "raise", "ref", "return", "shl", "shr", "static",
     "template", "try", "tuple", "type", "using", "var", "when", "while",
     "xor", "yield", "true", "false":
    tkKeyword
  of "int", "int8", "int16", "int32", "int64", "uint", "uint8", "uint16",
     "uint32", "uint64", "float", "float32", "float64", "bool", "char",
     "string", "cstring", "pointer", "void", "auto", "any", "untyped",
     "typed", "seq", "array", "openArray", "varargs", "set", "range",
     "lent", "sink", "owned", "RootObj", "RootRef":
    tkType
  else:
    tkPlain

proc addSpan(spans: var seq[HighlightSpan]; start, stop: int; kind: TokenKind) =
  if stop > start and kind != tkPlain:
    spans.add HighlightSpan(start: start, stop: stop, kind: kind)

proc scanLineComment(lx: Lexer; i: int): int =
  var j = i
  while j < lx.n and lx.text[j] != '\n':
    inc j
  j

proc scanNestedBlockComment(lx: Lexer; i, openerLen: int; closeStr: string): int =
  ## Scans a nestable block comment starting at `i`. `openerLen` is the
  ## length of the opening delimiter ("#[" = 2, "##[" = 3); `closeStr` is the
  ## matching closing delimiter.
  let openStr = lx.text[i ..< i + openerLen]
  var depth = 1
  var j = i + openerLen
  while j < lx.n and depth > 0:
    if lx.text[j] == '#' and j + openerLen <= lx.n and
       lx.text[j ..< j + openerLen] == openStr:
      inc depth
      j += openerLen
    elif lx.text[j] == closeStr[0] and j + closeStr.len <= lx.n and
         lx.text[j ..< j + closeStr.len] == closeStr:
      dec depth
      j += closeStr.len
    else:
      inc j
  j

proc scanQuoted(lx: Lexer; i: int): int =
  ## Scans a regular double-quoted string starting at the opening quote.
  var j = i + 1
  while j < lx.n:
    let c = lx.text[j]
    if c == '\\':
      j += 2
    elif c == '"':
      return j + 1
    else:
      inc j
  lx.n

proc scanTripleQuoted(lx: Lexer; i: int): int =
  ## Scans a triple-quoted string starting at the first of the three quotes.
  var j = i + 3
  while j < lx.n:
    if lx.text[j] == '"':
      var runEnd = j
      while runEnd < lx.n and lx.text[runEnd] == '"':
        inc runEnd
      if runEnd - j >= 3:
        return runEnd
      j = runEnd
    else:
      inc j
  lx.n

proc scanRawString(lx: Lexer; quotePos: int): int =
  ## Scans a raw string whose opening quote is at `quotePos`. Backslashes are
  ## not escapes in raw strings.
  if quotePos + 2 < lx.n and lx.text[quotePos + 1] == '"' and
     lx.text[quotePos + 2] == '"':
    return scanTripleQuoted(lx, quotePos)
  var j = quotePos + 1
  while j < lx.n:
    if lx.text[j] == '"':
      return j + 1
    inc j
  lx.n

proc scanCharLiteral(lx: Lexer; i: int): int =
  ## Returns the end of a char literal starting at `i`, or i+1 when the
  ## apostrophe does not form a terminated literal on this line.
  let limit = min(lx.n, i + 12)
  var j = i + 1
  while j < limit:
    let c = lx.text[j]
    if c == '\\':
      j += 2
    elif c == '\'':
      return j + 1
    elif c == '\n':
      break
    else:
      inc j
  i + 1

proc scanNumber(lx: Lexer; i: int): int =
  var j = i
  let t = lx.text
  # Base-prefixed literals: 0x..., 0o..., 0b...
  if t[j] == '0' and j + 1 < lx.n and t[j + 1] in {'x', 'X', 'o', 'O', 'b', 'B', 'c', 'C'}:
    j += 2
    while j < lx.n and (isIdentChar(t[j]) or t[j] == '_'):
      inc j
  else:
    while j < lx.n and (isDigit(t[j]) or t[j] == '_'):
      inc j
    if j < lx.n and t[j] == '.' and j + 1 < lx.n and isDigit(t[j + 1]):
      inc j
      while j < lx.n and (isDigit(t[j]) or t[j] == '_'):
        inc j
    if j < lx.n and t[j] in {'e', 'E'}:
      var k = j + 1
      if k < lx.n and t[k] in {'+', '-'}:
        inc k
      if k < lx.n and isDigit(t[k]):
        j = k
        while j < lx.n and (isDigit(t[j]) or t[j] == '_'):
          inc j
  # Type suffix such as 4'u8, 1.0'f32 or 0xFF'i64.
  if j + 1 < lx.n and t[j] == '\'' and isIdentStart(t[j + 1]):
    inc j
    while j < lx.n and isIdentChar(t[j]):
      inc j
  j

proc lexNim*(text: string): seq[HighlightSpan] =
  ## Classifies `text` into highlight spans. Byte offsets refer to `text`.
  result = @[]
  let lx = Lexer(text: text, n: text.len)
  var i = 0
  while i < lx.n:
    let c = text[i]
    if c in {' ', '\t', '\n', '\r', '\f', '\v'}:
      inc i
      continue

    if c == '#':
      if i + 2 < lx.n and text[i + 1] == '#' and text[i + 2] == '[':
        let j = scanNestedBlockComment(lx, i, 3, "]##")
        addSpan(result, i, j, tkComment)
        i = j
      elif i + 1 < lx.n and text[i + 1] == '[':
        let j = scanNestedBlockComment(lx, i, 2, "]#")
        addSpan(result, i, j, tkComment)
        i = j
      else:
        let j = scanLineComment(lx, i)
        addSpan(result, i, j, tkComment)
        i = j
      continue

    if isIdentStart(c):
      var j = i + 1
      while j < lx.n and isIdentChar(text[j]):
        inc j
      if j < lx.n and text[j] == '"':
        # Generalized raw string literal: r"...", re"...", fmt"""...""".
        let k = scanRawString(lx, j)
        addSpan(result, i, k, tkString)
        i = k
        continue
      let kind = keywordKind(text[i ..< j])
      addSpan(result, i, j, kind)
      i = j
      continue

    if isDigit(c):
      let j = scanNumber(lx, i)
      addSpan(result, i, j, tkNumber)
      i = j
      continue

    if c == '"':
      let j =
        if i + 2 < lx.n and text[i + 1] == '"' and text[i + 2] == '"':
          scanTripleQuoted(lx, i)
        else:
          scanQuoted(lx, i)
      addSpan(result, i, j, tkString)
      i = j
      continue

    if c == '\'':
      let j = scanCharLiteral(lx, i)
      addSpan(result, i, j, tkString)
      i = j
      continue

    if c == '{' and i + 1 < lx.n and text[i + 1] == '.':
      # Pragmas `{. ... .}`. If unterminated, the `{` stays plain text.
      var j = i + 2
      var found = -1
      while j + 1 < lx.n:
        if text[j] == '.' and text[j + 1] == '}':
          found = j + 2
          break
        inc j
      if found >= 0:
        addSpan(result, i, found, tkPragma)
        i = found
      else:
        inc i
      continue

    if c in OpChars:
      var j = i + 1
      while j < lx.n and text[j] in OpChars:
        inc j
      addSpan(result, i, j, tkOperator)
      i = j
      continue

    if c == '`':
      # Backtick-quoted identifier: `foo bar`.
      var j = i + 1
      while j < lx.n and text[j] != '`' and text[j] != '\n':
        inc j
      if j < lx.n and text[j] == '`':
        inc j
      addSpan(result, i, j, tkPlain)
      i = j
      continue

    # Punctuation and any other byte: plain text, advance one byte.
    inc i
