## Development harness: drives the real preview controller off-screen and
## writes PNG renders (light and dark) of the resulting AppKit view.
##
## Usage:
##   nim c -r --path:src tools/render_preview.nim -- <file> <output-prefix> [width height]
##
## This is a verification tool, not part of the app bundle.

import std/[os, strutils, times]
import darwin/objc/runtime
import darwin/objc/blocks
import nimlook/native/objc
import nimlook/extension/controller

proc render(view: ID; outPath: string; dark: bool; w, h: CGFloat; scrollY: CGFloat = 0.0) =
  let appearanceName = if dark: "NSAppearanceNameDarkAqua" else: "NSAppearanceNameAqua"
  let ap = sendId1(classObj("NSAppearance"), "appearanceNamed:", nsString(appearanceName))
  voidId(view, "setAppearance:", ap)
  voidRect(view, "setFrame:", NSMakeRect(0.0, 0.0, w, h))
  void0(view, "layoutSubtreeIfNeeded")
  if scrollY > 0.0:
    # Drive the scroll view the same way a scroller drag or wheel event would.
    let clip = sendId0(view, "contentView")
    voidPoint(clip, "scrollToPoint:", NSPoint(x: 0.0, y: scrollY))
    voidId(view, "reflectScrolledClipView:", clip)
  let b = sendRect0(view, "bounds")
  let rep = sendIdRect(view, "bitmapImageRepForCachingDisplayInRect:", b)
  voidRectId(view, "cacheDisplayInRect:toBitmapImageRep:", b, rep)
  let png = sendIdUIntId(rep, "representationUsingType:properties:", 4,
                         sendId0(classObj("NSDictionary"), "dictionary"))
  let ok = sendBoolIdBool(png, "writeToFile:atomically:", nsString(outPath), true)
  if not ok:
    echo "failed to write ", outPath
    quit(1)

when isMainModule:
  let args = commandLineParams()
  if args.len < 2:
    echo "usage: render_preview <file> <output-prefix> [width height [scrollY]]"
    quit(2)
  let path = args[0].absolutePath
  let prefix = args[1]
  let w = if args.len >= 4: parseFloat(args[2]).CGFloat else: 720.0
  let h = if args.len >= 4: parseFloat(args[3]).CGFloat else: 460.0
  let scrollY = if args.len >= 5: parseFloat(args[4]).CGFloat else: 0.0

  discard registerPreviewController()
  discard sendId0(classObj("NSApplication"), "sharedApplication")
  let cls = classByName(ControllerClassName)
  let ctrl = sendId0(sendId0(cast[ID](cls), "alloc"), "init")
  let view = sendId0(ctrl, "view")
  if view == nil:
    echo "controller view was not created"
    quit(1)

  var handlerCalled = false
  let blk = toBlock(proc(err: ID) = handlerCalled = true)
  let url = sendId1(classObj("NSURL"), "fileURLWithPath:", nsString(path))
  let sel = sel_registerName("preparePreviewOfFileAtURL:completionHandler:")
  let start = cpuTime()
  cast[proc(a: ID; b: SEL; c: ID; d: ID) {.cdecl.}](objc_msgSend)(
    ctrl, sel, url, cast[ID](blk))
  let elapsed = (cpuTime() - start) * 1000.0
  echo "prepare: handlerCalled=", handlerCalled, " elapsedMs=", formatFloat(elapsed, ffDecimal, 1)

  render(view, prefix & "_light.png", false, w, h, scrollY)
  render(view, prefix & "_dark.png", true, w, h, scrollY)
  echo "wrote ", prefix & "_light.png", " and ", prefix & "_dark.png"
