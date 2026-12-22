## Platform-neutral data model shared by the preview core and the UI layer.

type
  FileKind* = enum
    fkUnknown       ## not a NimLook-supported file (used in error previews)
    fkNimble        ## `.nimble` Nimble package definition
    fkNims          ## `.nims` NimScript
    fkNimblePaths   ## `nimble.paths` Nimble package search path file

  TokenKind* = enum
    tkPlain
    tkKeyword
    tkType
    tkString
    tkNumber
    tkComment
    tkOperator
    tkPragma

  HighlightSpan* = object
    start*: int       ## byte offset into Preview.text, inclusive
    stop*: int        ## byte offset into Preview.text, exclusive
    kind*: TokenKind

  PathEntryKind* = enum
    pePath            ## `--path:<value>`
    peNoNimblePath    ## `--noNimblePath`
    peComment         ## line starting with `#`
    peOther           ## any other non-empty line

  PathEntry* = object
    line*: int        ## 1-based line number in the original file
    kind*: PathEntryKind
    value*: string    ## unescaped path for pePath, trimmed text otherwise
    raw*: string      ## original line without the line terminator

  PreviewStatus* = enum
    psReady
    psEmpty
    psError

  Preview* = object
    status*: PreviewStatus
    kind*: FileKind
    fileName*: string
    text*: string             ## decoded text, line endings normalized to `\n`
    spans*: seq[HighlightSpan] ## syntax highlight spans for code kinds
    entries*: seq[PathEntry]   ## structured entries for nimble.paths
    errorTitle*: string
    errorDetail*: string
    truncated*: bool
    bytesShown*: int          ## number of source bytes represented by `text`
    bytesTotal*: int64        ## file size on disk

  DecodeStatus* = enum
    dsOk
    dsBinary
    dsInvalidUtf8
    dsInvalidUtf16

  DecodeResult* = object
    status*: DecodeStatus
    text*: string
    errorOffset*: int         ## byte offset in the input where decoding failed
    errorByte*: int           ## offending byte value, or -1
