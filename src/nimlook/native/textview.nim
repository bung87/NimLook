## Native preview surface: a scrollable, read-only NSTextView wrapped in an
## NSScrollView. AppKit handles rendering, selection, scrolling, text layout,
## and light/dark adaptation; Nim drives the content and sizing.

import std/math
import ../ui/styledtext
import ./objc
import ./attributed

const
  ViewWidthSizable = 2'u
  ViewHeightSizable = 16'u

proc newPreviewScrollView*(frame: NSRect): ID =
  ## Creates the preview view hierarchy. Returns the scroll view.
  let scroll = sendIdRect(allocObj("NSScrollView"), "initWithFrame:", frame)
  voidUInt(scroll, "setAutoresizingMask:", NSUInteger(ViewWidthSizable or ViewHeightSizable))
  voidInt(scroll, "setBorderType:", 0)
  voidBool(scroll, "setHasVerticalScroller:", true)
  voidBool(scroll, "setHasHorizontalScroller:", false)
  voidBool(scroll, "setAutohidesScrollers:", true)
  voidBool(scroll, "setDrawsBackground:", true)
  voidId(scroll, "setBackgroundColor:", systemColor("textBackgroundColor"))
  voidBool(scroll, "setAutomaticallyAdjustsContentInsets:", false)

  let tv = sendIdRect(allocObj("NSTextView"), "initWithFrame:", frame)
  voidBool(tv, "setEditable:", false)
  voidBool(tv, "setSelectable:", true)
  voidBool(tv, "setDrawsBackground:", false)
  voidBool(tv, "setVerticallyResizable:", true)
  voidBool(tv, "setHorizontallyResizable:", false)
  voidUInt(tv, "setAutoresizingMask:", NSUInteger(ViewWidthSizable))
  voidSize(tv, "setTextContainerInset:", NSSize(width: 16.0, height: 14.0))
  voidSize(tv, "setMinSize:", NSSize(width: 0.0, height: 0.0))
  voidSize(tv, "setMaxSize:", NSSize(width: 1.0e7, height: 1.0e7))

  let tc = sendId0(tv, "textContainer")
  voidBool(tc, "setWidthTracksTextView:", true)
  voidBool(tc, "setHeightTracksTextView:", false)
  voidDouble(tc, "setLineFragmentPadding:", 0.0)
  voidSize(tc, "setContainerSize:", NSSize(width: frame.size.width, height: 1.0e7))

  voidId(scroll, "setDocumentView:", tv)
  result = scroll

proc fitDocument*(scroll: ID) =
  ## Sizes the text view to the scroll view's current width and the laid-out
  ## text height so scrolling covers the whole document. Idempotent.
  let clip = sendId0(scroll, "contentView")
  let clipBounds = sendRect0(clip, "bounds")
  let width = clipBounds.size.width
  if width <= 0.0:
    return
  let tv = sendId0(scroll, "documentView")
  if tv == nil:
    return

  # Focused text views can grow horizontally; keep the preview width-bound.
  let tc = sendId0(tv, "textContainer")
  voidBool(tc, "setWidthTracksTextView:", true)

  let layout = sendId0(tv, "layoutManager")
  voidId(layout, "ensureLayoutForTextContainer:", tc)
  let used = sendRectId(layout, "usedRectForTextContainer:", tc)
  let inset = sendSize0(tv, "textContainerInset")
  let contentHeight = used.size.height + inset.height * 2.0 + 4.0
  let height = max(clipBounds.size.height, CGFloat(ceil(contentHeight)))

  let current = sendRect0(tv, "frame")
  if abs(current.size.width - width) > 0.5 or abs(current.size.height - height) > 0.5:
    voidRect(tv, "setFrame:", NSMakeRect(0.0, 0.0, width, height))

proc applyDocument*(scroll: ID; doc: StyledText) =
  ## Replaces the preview content and scrolls back to the top.
  let tv = sendId0(scroll, "documentView")
  if tv == nil:
    return
  let attributed = buildAttributedString(doc)
  voidId(sendId0(tv, "textStorage"), "setAttributedString:", attributed)
  fitDocument(scroll)
  # NSTextView is flipped, so (0, 0) is the top-left of the document.
  let clip = sendId0(scroll, "contentView")
  voidPoint(clip, "scrollToPoint:", NSPoint(x: 0.0, y: 0.0))
  voidId(scroll, "reflectScrolledClipView:", clip)
