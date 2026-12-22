## Preview assembly: bounded file reading, decoding, parsing and error
## reporting. Everything here is read-only and never executes file content.

import std/[os, posix, strformat, strutils, options]
import ./types, ./detect, ./textdecode, ./lexer, ./paths

const
  MaxPreviewBytes* = 512 * 1024   ## upper bound of source bytes parsed for one preview

proc formatBytes*(n: int64): string =
  if n < 1024:
    "$# bytes" % [$n]
  elif n < 1024 * 1024:
    fmt"{float64(n) / 1024.0:.1f} KB"
  else:
    fmt"{float64(n) / (1024.0 * 1024.0):.1f} MB"

proc kindDisplayName*(kind: FileKind): string =
  case kind
  of fkUnknown: "File"
  of fkNimble: "Nimble package"
  of fkNims: "NimScript"
  of fkNimblePaths: "Nimble paths"

proc errorPreview(kind: FileKind; fileName, title, detail: string): Preview =
  Preview(status: psError, kind: kind, fileName: fileName,
          errorTitle: title, errorDetail: detail)

proc trimIncompleteUtf8Tail(s: var string) =
  ## Drops a trailing, incomplete UTF-8 sequence produced by truncation.
  ## Only called when the input was cut at MaxPreviewBytes.
  var endPos = s.len
  var cont = 0
  while endPos > 0 and cont < 3 and (uint8(s[endPos - 1]) and 0xC0'u8) == 0x80'u8:
    dec endPos
    inc cont
  if endPos == 0:
    s.setLen(0)
    return
  let lead = uint8(s[endPos - 1])
  var need = 1
  if lead >= 0xF0'u8: need = 4
  elif lead >= 0xE0'u8: need = 3
  elif lead >= 0xC0'u8: need = 2
  if need > 1 and 1 + cont < need:
    s.setLen(endPos - 1)

proc trimIncompleteUtf16Tail(s: var string; bigEndian: bool) =
  ## Drops a dangling byte or high surrogate produced by truncation.
  if s.len mod 2 != 0:
    s.setLen(s.len - 1)
  if s.len >= 2:
    let u =
      if bigEndian: (uint16(uint8(s[^2])) shl 8) or uint16(uint8(s[^1]))
      else: uint16(uint8(s[^2])) or (uint16(uint8(s[^1])) shl 8)
    if u >= 0xD800'u16 and u <= 0xDBFF'u16:
      s.setLen(s.len - 2)

proc trimIncompleteTail(data: var string) =
  if data.len >= 2 and data[0 .. 1] == "\xFF\xFE":
    trimIncompleteUtf16Tail(data, bigEndian = false)
  elif data.len >= 2 and data[0 .. 1] == "\xFE\xFF":
    trimIncompleteUtf16Tail(data, bigEndian = true)
  else:
    trimIncompleteUtf8Tail(data)

proc readPrefix*(path: string; maxBytes: int): tuple[data: string; totalSize: int64; truncated: bool] =
  ## Reads at most `maxBytes` bytes from a regular file. Reports whether the
  ## file was longer than the cap without reading the remainder.
  ## Raises OSError / IOError on failure.
  if maxBytes < 0:
    raise newException(ValueError, "maxBytes must not be negative")
  let fd = posix.open(path.cstring, O_RDONLY)
  if fd < 0:
    raiseOSError(osLastError(), "Cannot open file")
  defer:
    discard posix.close(fd)
  var st: Stat
  if fstat(fd, st) != 0:
    raiseOSError(osLastError(), "Cannot stat file")
  if (int(st.st_mode) and int(S_IFMT)) != int(S_IFREG):
    raise newException(IOError, "Not a regular file")
  let size = int64(st.st_size)
  var data = newStringOfCap(int(min(size, int64(maxBytes))))
  var buf: array[65536, char]
  while data.len <= maxBytes:
    let want = min(buf.len, maxBytes + 1 - data.len)
    if want <= 0:
      break
    let n = posix.read(fd, addr buf[0], want)
    if n < 0:
      if osLastError() == OSErrorCode(EINTR):
        continue
      raiseOSError(osLastError(), "Cannot read file")
    if n == 0:
      break
    let oldLen = data.len
    data.setLen(oldLen + int(n))
    copyMem(addr data[oldLen], addr buf[0], int(n))
  var truncated = false
  if data.len > maxBytes:
    truncated = true
    data.setLen(maxBytes)
  var total = size
  if total < int64(data.len):
    total = int64(data.len)
  if total > int64(maxBytes):
    truncated = true
  (data, total, truncated)

proc makePreview*(path: string; raw: string; totalSize: int64; truncated: bool): Preview =
  ## Builds a preview from already-read file bytes. Pure; used by tests.
  let fileName = extractFilename(path)
  let kindOpt = kindForFileName(fileName)
  if kindOpt.isNone:
    return errorPreview(fkUnknown, fileName, "Unsupported file",
      "NimLook previews .nimble, .nims and nimble.paths files.")
  let kind = kindOpt.get()
  result = Preview(kind: kind, fileName: fileName, bytesTotal: totalSize,
                   truncated: truncated, bytesShown: raw.len)

  let decoded = decodeText(raw)
  case decoded.status
  of dsBinary:
    return errorPreview(kind, fileName, "Binary file",
      "This file contains binary data (a NUL byte at offset $#). NimLook previews text files only." %
      [$decoded.errorOffset])
  of dsInvalidUtf8:
    return errorPreview(kind, fileName, "Unsupported text encoding",
      "The file is not valid UTF-8: invalid byte 0x$# at offset $#. NimLook previews UTF-8 and UTF-16 text only." %
      [toHex(decoded.errorByte, 2), $decoded.errorOffset])
  of dsInvalidUtf16:
    return errorPreview(kind, fileName, "Unsupported text encoding",
      "The file has a UTF-16 byte order mark, but its contents are not valid UTF-16 (error at offset $#)." %
      [$decoded.errorOffset])
  of dsOk:
    discard

  result.text = decoded.text
  if result.text.len == 0:
    result.status = psEmpty
    return
  result.status = psReady
  case kind
  of fkNimble, fkNims:
    result.spans = lexNim(result.text)
  of fkNimblePaths:
    result.entries = parseNimblePaths(result.text)
  of fkUnknown:
    discard

proc loadPreview*(path: string; maxBytes: int = MaxPreviewBytes): Preview =
  ## Reads and prepares a preview of `path`. Never raises for file errors;
  ## failures become psError previews with a user-facing explanation.
  let fileName = extractFilename(path)
  let kindOpt = kindForFileName(fileName)
  if kindOpt.isNone:
    return errorPreview(fkUnknown, fileName, "Unsupported file",
      "NimLook previews .nimble, .nims and nimble.paths files.")
  let kind = kindOpt.get()
  try:
    var (data, totalSize, truncated) = readPrefix(path, maxBytes)
    if truncated:
      trimIncompleteTail(data)
    result = makePreview(path, data, totalSize, truncated)
  except OSError as e:
    result = errorPreview(kind, fileName, "Cannot read file", e.msg)
  except IOError as e:
    result = errorPreview(kind, fileName, "Cannot read file", e.msg)
