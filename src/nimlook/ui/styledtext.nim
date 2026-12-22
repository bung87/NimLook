## Platform-neutral styled text model produced by UI document builders and
## consumed by the AppKit renderer. Offsets are byte offsets into `text`.

type
  StyleId* = enum
    stBody
    stSecondary
    stTitle
    stSection
    stMono
    stKeyword
    stType
    stString
    stNumber
    stComment
    stOperator
    stPragma
    stPathIndex
    stPathValue
    stPathMeta
    stErrorTitle
    stErrorDetail
    stEmptyTitle
    stEmptyDetail
    stNotice      ## truncation banner shown above the document

  TextRun* = object
    start*: int   ## byte offset into StyledText.text, inclusive
    stop*: int    ## byte offset into StyledText.text, exclusive
    style*: StyleId

  StyledText* = object
    text*: string
    baseStyle*: StyleId
    runs*: seq[TextRun]    ## sorted, non-overlapping runs; baseStyle fills gaps
    lineSpacing*: float64
    paragraphSpacing*: float64
    tabbed*: bool          ## whether tabs align to 4-character tab stops

proc add*(doc: var StyledText; s: string; style: StyleId) =
  ## Appends `s` with `style`. Runs equal to the base style are implicit.
  if s.len == 0:
    return
  let start = doc.text.len
  doc.text.add s
  let stop = doc.text.len
  if style == doc.baseStyle:
    return
  if doc.runs.len > 0 and doc.runs[^1].stop == start and doc.runs[^1].style == style:
    doc.runs[^1].stop = stop
  else:
    doc.runs.add TextRun(start: start, stop: stop, style: style)

proc addLine*(doc: var StyledText; s: string; style: StyleId) =
  ## Appends `s` followed by a newline, both in `style`.
  doc.add(s, style)
  doc.add("\n", style)

proc addBaseLine*(doc: var StyledText; s: string = "") =
  ## Appends a line in the document's base style.
  doc.add(s, doc.baseStyle)
  doc.add("\n", doc.baseStyle)
