## Entry point of the Quick Look preview extension bundle.
##
## Quick Look loads the .appex executable and expects it to hand control to
## Foundation's NSExtensionMain, which reads the NSExtension dictionary from
## the bundle's Info.plist, instantiates NSExtensionPrincipalClass
## (NimLookPreviewController, defined in controller.nim) and runs the
## extension request loop.

import std/os
import ./controller

proc NSExtensionMain(argc: cint; argv: cstringArray): cint {.importc.}

when isMainModule:
  discard registerPreviewController()
  var args = @[getAppFilename()]
  for p in commandLineParams():
    args.add p
  let cargs = allocCStringArray(args)
  quit(int(NSExtensionMain(cint(args.len), cargs)))
