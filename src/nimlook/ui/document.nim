## Builds styled preview documents from a Preview. Pure Nim so the layout and
## wording can be unit-tested without AppKit.

import std/[strutils, strformat]
import ../core/types, ../core/preview
import ./styledtext

const
  PathsFileName* = "nimble.paths"

proc styleForToken(kind: TokenKind): StyleId =
  case kind
  of tkPlain: stMono
  of tkKeyword: stKeyword
  of tkType: stType
  of tkString: stString
  of tkNumber: stNumber
  of tkComment: stComment
  of tkOperator: stOperator
  of tkPragma: stPragma

proc codeDocument*(p: Preview): StyledText =
  ## Source preview for .nimble and .nims files.
  result = StyledText(baseStyle: stMono, text: p.text, lineSpacing: 3.0,
                      paragraphSpacing: 0.0, tabbed: true)
  for sp in p.spans:
    let style = styleForToken(sp.kind)
    if style == stMono or sp.stop <= sp.start:
      continue
    if result.runs.len > 0 and result.runs[^1].stop == sp.start and
       result.runs[^1].style == style:
      result.runs[^1].stop = sp.stop
    else:
      result.runs.add TextRun(start: sp.start, stop: sp.stop, style: style)

proc messageDocument*(p: Preview): StyledText =
  ## Empty-file and error states.
  result = StyledText(baseStyle: stBody, lineSpacing: 2.0, paragraphSpacing: 0.0)
  case p.status
  of psEmpty:
    result.addLine("Empty file", stEmptyTitle)
    result.add("“" & p.fileName & "” has no content.", stEmptyDetail)
  of psError:
    result.addLine(p.errorTitle, stErrorTitle)
    result.add(p.errorDetail, stErrorDetail)
  of psReady:
    discard

proc pathsDocument*(p: Preview): StyledText =
  ## Structured preview for nimble.paths: parsed search paths, a note about
  ## --noNimblePath, any unrecognized lines, then the original file text.
  result = StyledText(baseStyle: stBody, lineSpacing: 2.0, paragraphSpacing: 0.0,
                      tabbed: true)
  var pathEntries, noNimbleFlags, otherEntries: seq[PathEntry]
  for e in p.entries:
    case e.kind
    of pePath: pathEntries.add e
    of peNoNimblePath: noNimbleFlags.add e
    of peOther: otherEntries.add e
    of peComment: discard

  result.addLine("PACKAGE SEARCH PATHS", stSection)
  if pathEntries.len == 0:
    result.addBaseLine("No package search paths are configured.")
  else:
    let width = ($pathEntries.len).len
    for i, e in pathEntries:
      let idx = align($(i + 1), width)
      result.add(idx, stPathIndex)
      result.add("  ", stBody)
      result.addLine(e.value, stPathValue)

  if noNimbleFlags.len > 0:
    result.addBaseLine()
    result.addLine("CONFIGURATION", stSection)
    result.add("--noNimblePath", stPragma)
    result.addLine("   Nimble’s default package search path is disabled.", stSecondary)

  if otherEntries.len > 0:
    result.addBaseLine()
    result.addLine("OTHER LINES", stSection)
    for e in otherEntries:
      result.add("line " & $e.line, stPathMeta)
      result.add("   ", stBody)
      result.addLine(e.value, stMono)

  if p.text.len > 0:
    result.addBaseLine()
    result.addLine("ORIGINAL FILE", stSection)
    result.add(p.text, stMono)

proc buildDocument*(p: Preview): StyledText =
  ## Chooses the document layout for any preview state.
  if p.status == psReady:
    case p.kind
    of fkNimble, fkNims: return codeDocument(p)
    of fkNimblePaths: return pathsDocument(p)
    of fkUnknown: discard
  messageDocument(p)

proc withNotice*(doc: StyledText; notice: string): StyledText =
  ## Prepends `notice` as a highlighted line above `doc`, shifting all run
  ## offsets. Returns `doc` unchanged when `notice` is empty.
  if notice.len == 0:
    return doc
  result = StyledText(baseStyle: doc.baseStyle, lineSpacing: doc.lineSpacing,
                      paragraphSpacing: doc.paragraphSpacing, tabbed: doc.tabbed)
  result.text.add notice
  result.text.add "\n"
  result.runs.add TextRun(start: 0, stop: notice.len + 1, style: stNotice)
  result.text.add "\n"          # blank separator line in the base style
  let shift = result.text.len
  # `add` appended "\n" in the base style; append the body directly.
  result.text.add doc.text
  for run in doc.runs:
    result.runs.add TextRun(start: run.start + shift, stop: run.stop + shift, style: run.style)

proc truncationBanner*(p: Preview): string =
  ## Banner text shown above the preview when the file exceeded the parse
  ## limit; empty string when the whole file is shown.
  if not p.truncated:
    return ""
  fmt"Preview truncated — showing the first {formatBytes(int64(p.bytesShown))} of {formatBytes(p.bytesTotal)}"
