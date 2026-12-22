## Strict text decoding for preview input.
##
## Supported inputs:
##   * UTF-8 (with or without a UTF-8 BOM)
##   * UTF-16 LE / UTF-16 BE with a byte order mark
##
## Anything else is reported as an explicit error. Nothing is silently
## replaced or guessed: invalid UTF-8, malformed UTF-16 and binary data
## (NUL bytes) all surface as a DecodeResult with a specific status and
## byte offset.

import ./types

const
  Utf8Bom = "\xEF\xBB\xBF"
  Utf16LeBom = "\xFF\xFE"
  Utf16BeBom = "\xFE\xFF"

proc normalizeNewlines(s: string): string =
  ## Converts CRLF and lone CR line endings to LF. Returns `s` unchanged
  ## (no copy) when it contains no CR.
  var hasCr = false
  for c in s:
    if c == '\r':
      hasCr = true
      break
  if not hasCr:
    return s
  result = newStringOfCap(s.len)
  var i = 0
  while i < s.len:
    if s[i] == '\r':
      if i + 1 < s.len and s[i + 1] == '\n':
        inc i
      result.add '\n'
    else:
      result.add s[i]
    inc i

proc validUtf8At(s: string; i: int): int =
  ## Returns the length of the valid UTF-8 sequence starting at `i`, or 0 if
  ## the bytes at `i` are not a valid sequence.
  let n = s.len
  let b0 = uint8(s[i])
  template cont(k: int; lo, hi: uint8): bool =
    k < n and uint8(s[k]) >= lo and uint8(s[k]) <= hi
  if b0 < 0x80'u8:
    return 1
  elif b0 >= 0xC2'u8 and b0 <= 0xDF'u8:
    if cont(i + 1, 0x80'u8, 0xBF'u8): return 2
  elif b0 == 0xE0'u8:
    if cont(i + 1, 0xA0'u8, 0xBF'u8) and cont(i + 2, 0x80'u8, 0xBF'u8): return 3
  elif b0 >= 0xE1'u8 and b0 <= 0xEC'u8:
    if cont(i + 1, 0x80'u8, 0xBF'u8) and cont(i + 2, 0x80'u8, 0xBF'u8): return 3
  elif b0 == 0xED'u8:
    # Excludes UTF-16 surrogates U+D800..U+DFFF.
    if cont(i + 1, 0x80'u8, 0x9F'u8) and cont(i + 2, 0x80'u8, 0xBF'u8): return 3
  elif b0 >= 0xEE'u8 and b0 <= 0xEF'u8:
    if cont(i + 1, 0x80'u8, 0xBF'u8) and cont(i + 2, 0x80'u8, 0xBF'u8): return 3
  elif b0 == 0xF0'u8:
    if cont(i + 1, 0x90'u8, 0xBF'u8) and cont(i + 2, 0x80'u8, 0xBF'u8) and
       cont(i + 3, 0x80'u8, 0xBF'u8): return 4
  elif b0 >= 0xF1'u8 and b0 <= 0xF3'u8:
    if cont(i + 1, 0x80'u8, 0xBF'u8) and cont(i + 2, 0x80'u8, 0xBF'u8) and
       cont(i + 3, 0x80'u8, 0xBF'u8): return 4
  elif b0 == 0xF4'u8:
    if cont(i + 1, 0x80'u8, 0x8F'u8) and cont(i + 2, 0x80'u8, 0xBF'u8) and
       cont(i + 3, 0x80'u8, 0xBF'u8): return 4
  0

proc validateUtf8(s: string; start: int; res: var DecodeResult): bool =
  ## Validates `s[start .. ^1]` as UTF-8 and stores the validated slice in
  ## `res.text` (with line endings normalized).
  var i = start
  while i < s.len:
    let step = validUtf8At(s, i)
    if step == 0:
      res.status = dsInvalidUtf8
      res.errorOffset = i
      res.errorByte = int(uint8(s[i]))
      return false
    i += step
  res.status = dsOk
  if start == 0:
    res.text = normalizeNewlines(s)
  else:
    res.text = normalizeNewlines(s[start .. ^1])
  true

proc appendUtf8(dst: var string; cp: uint32) =
  if cp <= 0x7F'u32:
    dst.add char(cp)
  elif cp <= 0x7FF'u32:
    dst.add char(0xC0'u32 or (cp shr 6))
    dst.add char(0x80'u32 or (cp and 0x3F'u32))
  elif cp <= 0xFFFF'u32:
    dst.add char(0xE0'u32 or (cp shr 12))
    dst.add char(0x80'u32 or ((cp shr 6) and 0x3F'u32))
    dst.add char(0x80'u32 or (cp and 0x3F'u32))
  else:
    dst.add char(0xF0'u32 or (cp shr 18))
    dst.add char(0x80'u32 or ((cp shr 12) and 0x3F'u32))
    dst.add char(0x80'u32 or ((cp shr 6) and 0x3F'u32))
    dst.add char(0x80'u32 or (cp and 0x3F'u32))

proc decodeUtf16(data: string; start: int; bigEndian: bool; res: var DecodeResult) =
  let n = data.len
  if (n - start) mod 2 != 0:
    res.status = dsInvalidUtf16
    res.errorOffset = n - 1
    res.text.setLen(0)
    return
  var i = start
  var outText = newStringOfCap((n - start)) # roughly: BMP text shrinks or grows slightly
  template unitAt(k: int): uint16 =
    if bigEndian:
      (uint16(uint8(data[k])) shl 8) or uint16(uint8(data[k + 1]))
    else:
      uint16(uint8(data[k])) or (uint16(uint8(data[k + 1])) shl 8)
  while i < n:
    let u = unitAt(i)
    var cp: uint32
    if u >= 0xD800'u16 and u <= 0xDBFF'u16:
      if i + 3 >= n:
        res.status = dsInvalidUtf16
        res.errorOffset = i
        res.text.setLen(0)
        return
      let lo = unitAt(i + 2)
      if lo < 0xDC00'u16 or lo > 0xDFFF'u16:
        res.status = dsInvalidUtf16
        res.errorOffset = i + 2
        res.text.setLen(0)
        return
      cp = 0x10000'u32 + ((uint32(u) - 0xD800'u32) shl 10) + (uint32(lo) - 0xDC00'u32)
      i += 4
    elif u >= 0xDC00'u16 and u <= 0xDFFF'u16:
      res.status = dsInvalidUtf16
      res.errorOffset = i
      res.text.setLen(0)
      return
    else:
      cp = uint32(u)
      i += 2
    appendUtf8(outText, cp)
  res.status = dsOk
  res.text = normalizeNewlines(outText)

proc decodeText*(raw: string): DecodeResult =
  ## Decodes raw file bytes into preview text. Pure function; never raises.
  result.status = dsOk
  result.errorByte = -1

  # Binary data check: a NUL byte in a non-UTF-16 file is a strong signal.
  if raw.len >= 2 and (raw[0 .. 1] == Utf16LeBom or raw[0 .. 1] == Utf16BeBom):
    let bigEndian = raw[0 .. 1] == Utf16BeBom
    decodeUtf16(raw, 2, bigEndian, result)
    return

  var start = 0
  if raw.len >= 3 and raw[0 .. 2] == Utf8Bom:
    start = 3

  # Reject binary content before reporting UTF-8 errors: binary files are
  # usually not valid UTF-8 either, and "binary data" is the useful message.
  var i = start
  while i < raw.len:
    if raw[i] == '\0':
      result.status = dsBinary
      result.errorOffset = i
      result.errorByte = 0
      result.text.setLen(0)
      return
    inc i

  discard validateUtf8(raw, start, result)
