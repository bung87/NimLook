## Quick Look preview extension principal class, written in Nim.
##
## Quick Look instantiates the class named by NSExtensionPrincipalClass in the
## extension's Info.plist. Here that class is defined at runtime with the
## Objective-C runtime API (darwin bindings): it subclasses NSViewController
## and adopts QLPreviewingController. The two methods Quick Look needs are
## implemented by Nim procs with `cdecl` calling convention; everything they
## do (detection, decoding, lexing, layout decisions) runs in Nim.

import ../core/types
import ../core/preview
import ../ui/[styledtext, document]
import ../native/[objc, textview]

const
  ControllerClassName* = "NimLookPreviewController"

  # Objective-C type encodings for the methods we install.
  EncodingVoidNoArgs = "v16@0:8"
  EncodingPrepare = "v32@0:8@16@?24"

proc errorDocument(title, detail: string): StyledText =
  messageDocument(Preview(status: psError, kind: fkUnknown, fileName: "",
                          errorTitle: title, errorDetail: detail))

proc documentForPath(path: string): StyledText =
  let p = loadPreview(path)
  result = buildDocument(p)
  let banner = truncationBanner(p)
  if banner.len > 0:
    result = withNotice(result, banner)

proc loadViewImp(self: ID; cmd: SEL) {.cdecl.} =
  ## Quick Look asks for the preview view; build the scrollable text view.
  voidId(self, "setView:", newPreviewScrollView(NSMakeRect(0.0, 0.0, 640.0, 480.0)))

proc viewDidLayoutImp(self: ID; cmd: SEL) {.cdecl.} =
  ## Quick Look resizes the view to fit its panel; keep the document height in
  ## sync with the new width so the scroll range stays correct.
  let v = sendId0(self, "view")
  if v != nil:
    fitDocument(v)

proc prepareImp(self: ID; cmd: SEL; url: ID; handler: ID) {.cdecl.} =
  ## Called by Quick Look on the main thread with the file URL and a
  ## completion block (NSError *). Always calls the handler.
  var doc: StyledText
  try:
    let path = if url == nil: "" else: stringFromNS(sendId0(url, "path"))
    if path.len == 0:
      doc = errorDocument("Cannot preview file",
        "The preview request did not include a file path.")
    else:
      doc = documentForPath(path)
  except CatchableError as e:
    doc = errorDocument("Cannot preview file", e.msg)

  let v = sendId0(self, "view")
  if v != nil:
    applyDocument(v, doc)

  callBlock1(handler, nil)

proc registerPreviewController*(): ObjcClass =
  ## Defines the principal class once and returns it. Raises IOError when the
  ## runtime refuses a step; a missing protocol means the extension cannot
  ## work, so failing at load is preferable to an unexplained blank preview.
  result = classByName(ControllerClassName)
  if result != nil:
    return

  let cls = defineClass(ControllerClassName, "NSViewController")
  if cls == nil:
    raise newException(IOError, "Cannot allocate Objective-C class " & ControllerClassName)
  if not hasProtocol("QLPreviewingController"):
    raise newException(IOError,
      "QLPreviewingController protocol is unavailable (QuickLookUI not linked)")
  if not addProtocolToClass(cls, "QLPreviewingController"):
    raise newException(IOError, "Cannot adopt QLPreviewingController")
  if not addMethodToClass(cls, "loadView", cast[pointer](loadViewImp), EncodingVoidNoArgs):
    raise newException(IOError, "Cannot install loadView")
  if not addMethodToClass(cls, "viewDidLayout", cast[pointer](viewDidLayoutImp), EncodingVoidNoArgs):
    raise newException(IOError, "Cannot install viewDidLayout")
  if not addMethodToClass(cls, "preparePreviewOfFileAtURL:completionHandler:",
                          cast[pointer](prepareImp), EncodingPrepare):
    raise newException(IOError, "Cannot install preparePreviewOfFileAtURL:completionHandler:")
  registerDefinedClass(cls)
  result = cls
