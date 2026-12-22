## Minimal Objective-C messaging layer.
##
## The darwin package provides the Objective-C runtime bindings (class lookup,
## dynamic class creation, message dispatch symbol); this module adds only the
## few typed message-send wrappers that NimLook needs. Keeping the wrappers
## explicit here means the rest of the native code reads as ordinary calls and
## stays free of raw pointer casts.
##
## Struct-returning sends use objc_msgSend_stret on x86_64 (where the ABI
## requires it) and plain objc_msgSend everywhere else.

{.passL: "-framework Foundation -framework AppKit -framework QuickLookUI".}

import darwin/objc/runtime
import darwin/foundation/[nsgeometry, nsrange]
import darwin/core_graphics/cggeometry

export ID, SEL, ObjcClass, IMP
export NSRect, NSSize, NSPoint, NSRange, NSInteger, NSUInteger, CGFloat
export NSMakeRect, NSMakePoint, NSMakeSize

type
  MsgSendId0 = proc(a: ID; b: SEL): ID {.cdecl.}

proc rawSel(name: string): SEL {.inline.} =
  sel_registerName(name.cstring)

proc classObj*(name: string): ID {.inline.} =
  ## Returns the Class object for `name` as an ID, or nil when absent.
  cast[ID](getClass(name))

proc allocObj*(className: string): ID {.inline.} =
  ## Sends `alloc` to the class; the caller owns the returned instance.
  cast[proc(cls: ID; b: SEL): ID {.cdecl.}](objc_msgSend)(classObj(className), rawSel("alloc"))

proc nsString*(s: string): ID {.inline.} =
  ## Autoreleased NSString from UTF-8 bytes.
  cast[proc(cls: ID; b: SEL; c: cstring): ID {.cdecl.}](objc_msgSend)(
    classObj("NSString"), rawSel("stringWithUTF8String:"), s.cstring)

proc stringFromNS*(ns: ID): string =
  ## Copies an NSString's UTF-8 bytes into a Nim string. Returns "" for nil.
  if ns == nil:
    return ""
  let p = cast[proc(a: ID; b: SEL): pointer {.cdecl.}](objc_msgSend)(ns, rawSel("UTF8String"))
  if p == nil:
    return ""
  $cast[cstring](p)

# ---------------------------------------------------------------- returning id

proc sendId0*(o: ID; s: string): ID {.inline.} =
  cast[proc(a: ID; b: SEL): ID {.cdecl.}](objc_msgSend)(o, rawSel(s))

proc sendId1*(o: ID; s: string; a: ID): ID {.inline.} =
  cast[proc(a: ID; b: SEL; c: ID): ID {.cdecl.}](objc_msgSend)(o, rawSel(s), a)

proc sendId2*(o: ID; s: string; a, b: ID): ID {.inline.} =
  cast[proc(a: ID; b: SEL; c, d: ID): ID {.cdecl.}](objc_msgSend)(o, rawSel(s), a, b)

proc sendId3*(o: ID; s: string; a, b, c: ID): ID {.inline.} =
  cast[proc(a: ID; b: SEL; c, d, e: ID): ID {.cdecl.}](objc_msgSend)(o, rawSel(s), a, b, c)

proc sendIdRect*(o: ID; s: string; r: NSRect): ID {.inline.} =
  cast[proc(a: ID; b: SEL; c: NSRect): ID {.cdecl.}](objc_msgSend)(o, rawSel(s), r)

proc sendIdFF*(o: ID; s: string; a, b: CGFloat): ID {.inline.} =
  cast[proc(a: ID; b: SEL; c, d: CGFloat): ID {.cdecl.}](objc_msgSend)(o, rawSel(s), a, b)

proc sendIdRectMaskBackingDefer*(o: ID; s: string; r: NSRect; mask, backing: NSUInteger;
                                 shouldDefer: bool): ID {.inline.} =
  cast[proc(a: ID; b: SEL; c: NSRect; d, e: NSUInteger; f: bool): ID {.cdecl.}](
    objc_msgSend)(o, rawSel(s), r, mask, backing, shouldDefer)

proc sendIdUIntId*(o: ID; s: string; a: NSUInteger; b: ID): ID {.inline.} =
  cast[proc(a: ID; b: SEL; c: NSUInteger; d: ID): ID {.cdecl.}](objc_msgSend)(
    o, rawSel(s), a, b)

proc sendIdTitleActionKey*(o: ID; s, title, actionName, key: string): ID {.inline.} =
  ## For `initWithTitle:action:keyEquivalent:` (id, SEL, id, SEL, id).
  cast[proc(a: ID; b: SEL; c: ID; d: SEL; e: ID): ID {.cdecl.}](objc_msgSend)(
    o, rawSel(s), nsString(title), rawSel(actionName), nsString(key))

proc sendUInt0*(o: ID; s: string): NSUInteger {.inline.} =
  cast[proc(a: ID; b: SEL): NSUInteger {.cdecl.}](objc_msgSend)(o, rawSel(s))

# ---------------------------------------------------------------- BOOL

proc sendBoolId*(o: ID; s: string; a: ID): bool {.inline.} =
  cast[proc(a: ID; b: SEL; c: ID): bool {.cdecl.}](objc_msgSend)(o, rawSel(s), a)

proc sendBoolIdBool*(o: ID; s: string; a: ID; b: bool): bool {.inline.} =
  cast[proc(a: ID; b: SEL; c: ID; d: bool): bool {.cdecl.}](objc_msgSend)(
    o, rawSel(s), a, b)

proc sendBoolInt*(o: ID; s: string; a: NSInteger): bool {.inline.} =
  cast[proc(a: ID; b: SEL; c: NSInteger): bool {.cdecl.}](objc_msgSend)(o, rawSel(s), a)

# ---------------------------------------------------------------- structs

proc sendRect0*(o: ID; s: string): NSRect {.inline.} =
  # On x86_64 a struct larger than 16 bytes is returned through a hidden
  # pointer (objc_msgSend_stret). On arm64 the normal msgSend returns it.
  when sizeof(NSRect) > 2 * sizeof(pointer) and not defined(arm64):
    cast[proc(res: ptr NSRect; a: ID; b: SEL) {.cdecl.}](objc_msgSend_stret)(
      addr result, o, rawSel(s))
  else:
    result = cast[proc(a: ID; b: SEL): NSRect {.cdecl.}](objc_msgSend)(o, rawSel(s))

proc sendRectId*(o: ID; s: string; a: ID): NSRect {.inline.} =
  when sizeof(NSRect) > 2 * sizeof(pointer) and not defined(arm64):
    cast[proc(res: ptr NSRect; a: ID; b: SEL; c: ID) {.cdecl.}](objc_msgSend_stret)(
      addr result, o, rawSel(s), a)
  else:
    result = cast[proc(a: ID; b: SEL; c: ID): NSRect {.cdecl.}](objc_msgSend)(
      o, rawSel(s), a)

proc sendSize0*(o: ID; s: string): NSSize {.inline.} =
  # NSSize is two CGFloats (16 bytes), returned in registers on both ABIs.
  cast[proc(a: ID; b: SEL): NSSize {.cdecl.}](objc_msgSend)(o, rawSel(s))

# ---------------------------------------------------------------- returning void

proc void0*(o: ID; s: string) {.inline.} =
  cast[proc(a: ID; b: SEL) {.cdecl.}](objc_msgSend)(o, rawSel(s))

proc voidId*(o: ID; s: string; a: ID) {.inline.} =
  cast[proc(a: ID; b: SEL; c: ID) {.cdecl.}](objc_msgSend)(o, rawSel(s), a)

proc voidBool*(o: ID; s: string; a: bool) {.inline.} =
  cast[proc(a: ID; b: SEL; c: bool) {.cdecl.}](objc_msgSend)(o, rawSel(s), a)

proc voidInt*(o: ID; s: string; a: NSInteger) {.inline.} =
  cast[proc(a: ID; b: SEL; c: NSInteger) {.cdecl.}](objc_msgSend)(o, rawSel(s), a)

proc voidUInt*(o: ID; s: string; a: NSUInteger) {.inline.} =
  cast[proc(a: ID; b: SEL; c: NSUInteger) {.cdecl.}](objc_msgSend)(o, rawSel(s), a)

proc voidDouble*(o: ID; s: string; a: CGFloat) {.inline.} =
  cast[proc(a: ID; b: SEL; c: CGFloat) {.cdecl.}](objc_msgSend)(o, rawSel(s), a)

proc voidSize*(o: ID; s: string; a: NSSize) {.inline.} =
  cast[proc(a: ID; b: SEL; c: NSSize) {.cdecl.}](objc_msgSend)(o, rawSel(s), a)

proc voidRect*(o: ID; s: string; a: NSRect) {.inline.} =
  cast[proc(a: ID; b: SEL; c: NSRect) {.cdecl.}](objc_msgSend)(o, rawSel(s), a)

proc voidPoint*(o: ID; s: string; a: NSPoint) {.inline.} =
  cast[proc(a: ID; b: SEL; c: NSPoint) {.cdecl.}](objc_msgSend)(o, rawSel(s), a)

proc voidRectId*(o: ID; s: string; r: NSRect; a: ID) {.inline.} =
  cast[proc(a: ID; b: SEL; c: NSRect; d: ID) {.cdecl.}](objc_msgSend)(o, rawSel(s), r, a)

proc voidSelArg*(o: ID; s: string; actionName: string) {.inline.} =
  ## For setters that take a selector, e.g. `setAction:`.
  cast[proc(a: ID; b: SEL; c: SEL) {.cdecl.}](objc_msgSend)(o, rawSel(s), rawSel(actionName))

proc voidAttr*(o: ID; s: string; key, value: ID; r: NSRange) {.inline.} =
  ## For `addAttribute:value:range:`.
  cast[proc(a: ID; b: SEL; c: ID; d: ID; e: NSRange) {.cdecl.}](objc_msgSend)(
    o, rawSel(s), key, value, r)

# ---------------------------------------------------------------- blocks

proc callBlock1*(blk: ID; arg: ID) =
  ## Invokes a one-argument Objective-C block. The invoke function pointer
  ## sits at word index 2 of a block literal (isa, flags/reserved, invoke).
  if blk == nil:
    return
  let invoke = cast[proc(b: ID; a: ID) {.cdecl.}](cast[ptr UncheckedArray[pointer]](blk)[2])
  invoke(blk, arg)

# ---------------------------------------------------------------- runtime setup

proc classByName*(name: string): ObjcClass =
  getClass(name)

proc defineClass*(name, superName: string): ObjcClass =
  allocateClassPair(getClass(superName), name, 0)

proc addMethodToClass*(cls: ObjcClass; name: string; imp: pointer; types: string): bool =
  addMethod(cls, rawSel(name), cast[IMP](imp), types)

proc hasProtocol*(protocolName: string): bool =
  ## True when the named Objective-C protocol is registered in this process.
  ## Protocols come from linked frameworks, so e.g. QLPreviewingController is
  ## only visible when QuickLookUI is linked.
  cast[pointer](getProtocol(protocolName)) != nil

proc addProtocolToClass*(cls: ObjcClass; protocolName: string): bool =
  ## Adds a protocol that must already be loaded (see hasProtocol).
  addProtocol(cls, getProtocol(protocolName))

proc registerDefinedClass*(cls: ObjcClass) =
  registerClassPair(cls)
