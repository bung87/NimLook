## Converts a platform-neutral StyledText document into an
## NSAttributedString using native AppKit fonts and semantic system colors,
## so previews follow the current light/dark appearance and system text size.

import ../ui/styledtext
import ./objc

type
  FontKind = enum
    fkSystem, fkMono

  StyleSpec = object
    kind: FontKind
    size: CGFloat
    weight: CGFloat       ## NSFontWeight: regular 0.0, medium 0.23, semibold 0.30, bold 0.40
    color: string         ## NSColor class method name (semantic, appearance-aware)

const
  WeightRegular = 0.0
  WeightMedium = 0.23
  WeightSemibold = 0.30
  MonoSize = 12.5

proc systemColor*(name: string): ID {.inline.} =
  ## `[NSColor <name>]` for a class property such as `labelColor`.
  sendId0(classObj("NSColor"), name)

proc specFor(style: StyleId): StyleSpec =
  result =
    case style
    of stBody:
      StyleSpec(kind: fkSystem, size: 13.0, weight: WeightRegular, color: "labelColor")
    of stSecondary:
      StyleSpec(kind: fkSystem, size: 11.5, weight: WeightRegular, color: "secondaryLabelColor")
    of stTitle, stErrorTitle, stEmptyTitle:
      StyleSpec(kind: fkSystem, size: 21.0, weight: WeightSemibold, color: "labelColor")
    of stSection:
      StyleSpec(kind: fkSystem, size: 11.0, weight: WeightSemibold, color: "secondaryLabelColor")
    of stMono:
      StyleSpec(kind: fkMono, size: MonoSize, weight: WeightRegular, color: "labelColor")
    of stKeyword:
      StyleSpec(kind: fkMono, size: MonoSize, weight: WeightSemibold, color: "systemPinkColor")
    of stType:
      StyleSpec(kind: fkMono, size: MonoSize, weight: WeightRegular, color: "systemPurpleColor")
    of stString:
      StyleSpec(kind: fkMono, size: MonoSize, weight: WeightRegular, color: "systemRedColor")
    of stNumber:
      StyleSpec(kind: fkMono, size: MonoSize, weight: WeightRegular, color: "systemBlueColor")
    of stComment:
      StyleSpec(kind: fkMono, size: MonoSize, weight: WeightRegular, color: "systemGreenColor")
    of stOperator:
      StyleSpec(kind: fkMono, size: MonoSize, weight: WeightRegular, color: "labelColor")
    of stPragma:
      StyleSpec(kind: fkMono, size: MonoSize, weight: WeightMedium, color: "systemOrangeColor")
    of stPathIndex, stPathMeta:
      StyleSpec(kind: fkMono, size: 11.5, weight: WeightRegular, color: "secondaryLabelColor")
    of stPathValue:
      StyleSpec(kind: fkMono, size: MonoSize, weight: WeightMedium, color: "labelColor")
    of stErrorDetail, stEmptyDetail:
      StyleSpec(kind: fkSystem, size: 13.0, weight: WeightRegular, color: "secondaryLabelColor")
    of stNotice:
      StyleSpec(kind: fkSystem, size: 12.0, weight: WeightMedium, color: "systemOrangeColor")

# Cached immutable AppKit objects, one per style. Semantic NSColors and
# NSFonts are appearance-independent objects (colors resolve at draw time).
var fontCache: array[StyleId, ID]
var colorCache: array[StyleId, ID]

proc fontFor(style: StyleId): ID =
  if fontCache[style] == nil:
    let spec = specFor(style)
    if spec.kind == fkMono:
      fontCache[style] = sendIdFF(classObj("NSFont"),
        "monospacedSystemFontOfSize:weight:", spec.size, spec.weight)
    else:
      fontCache[style] = sendIdFF(classObj("NSFont"),
        "systemFontOfSize:weight:", spec.size, spec.weight)
  fontCache[style]

proc colorFor(style: StyleId): ID =
  if colorCache[style] == nil:
    colorCache[style] = systemColor(specFor(style).color)
  colorCache[style]

proc paragraphStyleFor(doc: StyledText): ID =
  let p = sendId0(allocObj("NSMutableParagraphStyle"), "init")
  voidDouble(p, "setLineSpacing:", CGFloat(doc.lineSpacing))
  voidDouble(p, "setParagraphSpacing:", CGFloat(doc.paragraphSpacing))
  if doc.tabbed:
    # Align tabs to four characters of the mono font.
    let font = fontFor(stMono)
    let adv = sendSize0(font, "maximumAdvancement")
    let tabWidth = if adv.width > 0.0: adv.width * 4.0 else: 30.0
    voidDouble(p, "setDefaultTabInterval:", tabWidth)
  result = p

proc utf16Offsets*(text: string): seq[int] =
  ## Maps every UTF-8 byte boundary of `text` to its UTF-16 code unit offset
  ## (the unit NSAttributedString ranges use). Result length is text.len + 1.
  result = newSeq[int](text.len + 1)
  var i = 0
  var units = 0
  while i < text.len:
    let b = uint8(text[i])
    var width = 1
    if b >= 0xF0'u8: width = 4
    elif b >= 0xE0'u8: width = 3
    elif b >= 0xC0'u8: width = 2
    let step = min(width, text.len - i)
    for k in 0 ..< step:
      result[i + k] = units
    units += (if width == 4 and step == 4: 2 else: 1)
    i += step
  result[text.len] = units

var NSFontAttributeName {.importc.}: ID
var NSForegroundColorAttributeName {.importc.}: ID
var NSParagraphStyleAttributeName {.importc.}: ID

proc buildAttributedString*(doc: StyledText): ID =
  ## Builds an NSAttributedString for `doc`. Returns an owned object.
  let text = doc.text
  let s = nsString(text)
  let astr = sendId1(allocObj("NSMutableAttributedString"), "initWithString:", s)
  let offsets = utf16Offsets(text)
  let total = NSUInteger(offsets[text.len])
  let full = NSRange(location: 0.NSUInteger, length: total)

  let baseFont = fontFor(doc.baseStyle)
  let baseColor = colorFor(doc.baseStyle)
  let para = paragraphStyleFor(doc)
  voidAttr(astr, "addAttribute:value:range:", NSFontAttributeName, baseFont, full)
  voidAttr(astr, "addAttribute:value:range:", NSForegroundColorAttributeName, baseColor, full)
  voidAttr(astr, "addAttribute:value:range:", NSParagraphStyleAttributeName, para, full)

  for run in doc.runs:
    if run.stop <= run.start or run.start < 0 or run.stop > text.len:
      continue
    let loc = offsets[run.start]
    let stop = offsets[run.stop]
    if stop <= loc:
      continue
    let r = NSRange(location: NSUInteger(loc), length: NSUInteger(stop - loc))
    if run.style != doc.baseStyle:
      voidAttr(astr, "addAttribute:value:range:", NSFontAttributeName,
               fontFor(run.style), r)
      voidAttr(astr, "addAttribute:value:range:", NSForegroundColorAttributeName,
               colorFor(run.style), r)
  result = astr
