## File kind detection from the file name.
##
## `nimble.paths` is matched by its exact file name, never by extension:
## the extension of `nimble.paths` is `.paths`, which would also match
## unrelated files such as `search.paths`.

import std/[options, os, strutils]
import ./types

const
  NimblePathsFileName* = "nimble.paths"

proc kindForFileName*(fileName: string): Option[FileKind] =
  ## Determines the NimLook file kind from a file name (not a full path).
  let name = extractFilename(fileName)
  if name == NimblePathsFileName:
    return some(fkNimblePaths)
  let ext = splitFile(name).ext.toLowerAscii()
  case ext
  of ".nimble": some(fkNimble)
  of ".nims": some(fkNims)
  else: none(FileKind)

proc expectedFileNames*(): seq[string] =
  ## Human-readable list of the supported file names, for messages and UI.
  @[".nimble", ".nims", NimblePathsFileName]
