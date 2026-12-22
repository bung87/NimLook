## NimLook host application.
##
## The app exists to host the Quick Look extension bundle (macOS discovers
## extensions inside the hosting application's PlugIns directory). Its own
## window is deliberately minimal: a short explanation of what NimLook
## previews, how to enable the extension, and two actions.

import ../ui/styledtext
import ../native/[objc, attributed, textview]

const
  ActionsClassName = "NimLookActions"
  WindowWidth = 580.0
  WindowHeight = 460.0

  # NSWindowStyleMask
  StyleTitled = 1'u
  StyleClosable = 2'u
  StyleMiniaturizable = 4'u
  # NSBackingStoreType
  BackingBuffered = 2'u
  # NSBezelStyle
  BezelRounded = 1

proc infoDocument(): StyledText =
  result = StyledText(baseStyle: stBody, lineSpacing: 2.5)
  result.addLine("NimLook", stTitle)
  result.addBaseLine("Quick Look previews for Nim configuration and package files.")
  result.addBaseLine()
  result.addLine("PREVIEWS", stSection)
  result.add("  .nimble", stMono)
  result.addLine("       Nimble package definitions", stBody)
  result.add("  .nims", stMono)
  result.addLine("         NimScript build scripts", stBody)
  result.add("  nimble.paths", stMono)
  result.addLine("   Nimble package search paths", stBody)
  result.addBaseLine()
  result.addLine("TURN IT ON", stSection)
  result.addBaseLine("1. Keep NimLook in Applications and open it once.")
  result.addBaseLine("2. Open System Settings > Privacy & Security > Extensions > Quick Look and turn on NimLook.")
  result.addBaseLine("3. Select a .nimble, .nims or nimble.paths file in Finder and press Space.")
  result.addBaseLine()
  result.addLine("NOTES", stSection)
  result.add("nimble.paths", stMono)
  result.addLine(" is matched through the .paths extension because macOS matches only the last extension; other .paths files open as unsupported.", stSecondary)
  result.addBaseLine("Previews are read-only. NimLook never runs package code and makes no network requests.")

# ---------------------------------------------------------------- actions

proc openExtensionsImp(self: ID; cmd: SEL; sender: ID) {.cdecl.} =
  let workspace = sendId0(classObj("NSWorkspace"), "sharedWorkspace")
  let url = sendId1(classObj("NSURL"), "URLWithString:",
    nsString("x-apple.systempreferences:com.apple.ExtensionsPreferences"))
  discard sendBoolId(workspace, "openURL:", url)

proc quitNimLookImp(self: ID; cmd: SEL; sender: ID) {.cdecl.} =
  let app = sendId0(classObj("NSApplication"), "sharedApplication")
  voidId(app, "terminate:", nil)

proc registerActions(): ObjcClass =
  result = classByName(ActionsClassName)
  if result != nil:
    return
  let cls = defineClass(ActionsClassName, "NSObject")
  if cls == nil:
    raise newException(IOError, "Cannot allocate Objective-C class " & ActionsClassName)
  if not addMethodToClass(cls, "openExtensions:", cast[pointer](openExtensionsImp), "v24@0:8@16"):
    raise newException(IOError, "Cannot install openExtensions:")
  if not addMethodToClass(cls, "quitNimLook:", cast[pointer](quitNimLookImp), "v24@0:8@16"):
    raise newException(IOError, "Cannot install quitNimLook:")
  registerDefinedClass(cls)
  result = cls

# ---------------------------------------------------------------- menu and window

proc installMainMenu(app: ID) =
  let mainMenu = sendId1(allocObj("NSMenu"), "initWithTitle:", nsString(""))
  let appItem = sendId0(allocObj("NSMenuItem"), "init")
  let appMenu = sendId1(allocObj("NSMenu"), "initWithTitle:", nsString("NimLook"))
  let quitItem = sendIdTitleActionKey(allocObj("NSMenuItem"),
    "initWithTitle:action:keyEquivalent:", "Quit NimLook", "terminate:", "q")
  voidId(appMenu, "addItem:", quitItem)
  voidId(appItem, "setSubmenu:", appMenu)
  voidId(mainMenu, "addItem:", appItem)
  voidId(app, "setMainMenu:", mainMenu)

proc makeButton(title, action: string; target: ID; frame: NSRect): ID =
  let b = sendIdRect(allocObj("NSButton"), "initWithFrame:", frame)
  voidId(b, "setTitle:", nsString(title))
  voidInt(b, "setBezelStyle:", BezelRounded)
  voidId(b, "setTarget:", target)
  voidSelArg(b, "setAction:", action)
  result = b

proc buildWindow(actions: ID): ID =
  let style = NSUInteger(StyleTitled or StyleClosable or StyleMiniaturizable)
  let win = sendIdRectMaskBackingDefer(allocObj("NSWindow"),
    "initWithContentRect:styleMask:backing:defer:",
    NSMakeRect(0.0, 0.0, WindowWidth, WindowHeight), style, BackingBuffered, false)
  voidId(win, "setTitle:", nsString("NimLook"))
  voidBool(win, "setReleasedWhenClosed:", false)

  let content = sendId0(win, "contentView")

  let buttonsY = 20.0
  let buttonsH = 32.0
  let settings = makeButton("Open Extensions Settings", "openExtensions:", actions,
    NSMakeRect(112.0, buttonsY, 240.0, buttonsH))
  voidId(settings, "setKeyEquivalent:", nsString("\r"))
  voidId(content, "addSubview:", settings)

  let quit = makeButton("Quit NimLook", "quitNimLook:", actions,
    NSMakeRect(364.0, buttonsY, 104.0, buttonsH))
  voidId(content, "addSubview:", quit)

  # The information pane reuses the preview text surface: read-only,
  # selectable, width-bound, and scrollable if the system text size grows.
  let info = newPreviewScrollView(NSMakeRect(0.0, 66.0, WindowWidth, WindowHeight - 66.0))
  voidId(content, "addSubview:", info)
  applyDocument(info, infoDocument())

  void0(win, "center")
  result = win

proc runApplication*() =
  let app = sendId0(classObj("NSApplication"), "sharedApplication")
  discard sendBoolInt(app, "setActivationPolicy:", 0) # Regular
  let actionsCls = registerActions()
  let actions = sendId0(sendId0(cast[ID](actionsCls), "alloc"), "init")
  installMainMenu(app)
  let window = buildWindow(actions)
  voidId(window, "makeKeyAndOrderFront:", nil)
  voidBool(app, "activateIgnoringOtherApps:", true)
  void0(app, "run")

when isMainModule:
  runApplication()
