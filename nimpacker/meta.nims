# NimPacker package metadata for NimLook.
#
# Consumed by `nimpacker build --target:macos`. Declares the exported UTTypes,
# the document types the host app claims, and the Quick Look preview extension
# that NimPacker compiles and embeds at Contents/PlugIns/NimLookPreview.appex.

productName = "NimLook"
bundleIdentifier = "com.nimlook.NimLook"
minimumSystemVersion = "13.0"
macosCategory = "public.app-category.developer-tools"
copyright = "Copyright (c) 2026 NimLook contributors"
appUsesNonExemptEncryption = false
supportedPlatforms = @["MacOSX"]
CFBundleDevelopmentRegion = "en"
CFBundleShortVersionString = "0.1.0"
CFBundleVersion = "1"

# Uniform Type Identifiers owned by NimLook.
#
# .nimble and .nims are ordinary extension-based types. nimble.paths is the
# compromise documented in docs/limitations.md: LaunchServices matches only
# the last filename extension ("paths") and ignores multi-dot extension tags
# such as "nimble.paths" as well as `public.filename-pattern`. The extension
# therefore declares the .paths tag and verifies the exact file name inside
# the preview request.
exportedTypeDeclarations = @[
  ExportedTypeDeclaration(
    identifier: "com.nimlook.nimble",
    description: "Nimble package definition",
    conformsTo: @["public.plain-text"],
    tagSpec: TagSpec(exts: @["nimble"])
  ),
  ExportedTypeDeclaration(
    identifier: "com.nimlook.nims",
    description: "NimScript",
    conformsTo: @["public.plain-text"],
    tagSpec: TagSpec(exts: @["nims"])
  ),
  ExportedTypeDeclaration(
    identifier: "com.nimlook.nimble-paths",
    description: "Nimble package search paths",
    conformsTo: @["public.plain-text"],
    tagSpec: TagSpec(exts: @["paths"])
  )
]

# Document types: let Finder resolve these files to NimLook as a viewer.
# nimble.paths is deliberately NOT claimed for .paths here: the app does not
# open files, only previews them, and claiming every .paths document would be
# misleading. The UTI above is still exported so the type exists system-wide.
fileAssociations = @[
  DocumentType(
    name: "Nimble package definition",
    exts: @["nimble"],
    utis: @["com.nimlook.nimble"],
    role: DocumentTypeRole.Viewer,
    rank: HandlerRank.Owner
  ),
  DocumentType(
    name: "NimScript",
    exts: @["nims"],
    utis: @["com.nimlook.nims"],
    role: DocumentTypeRole.Viewer,
    rank: HandlerRank.Owner
  )
]

extensions = @[
  ExtensionTarget(
    name: "NimLookPreview",
    source: "src/nimlook/extension/extmain.nim",
    bundleIdentifier: "com.nimlook.NimLook.Preview",
    executableName: "NimLookPreview",
    displayName: "NimLook Preview",
    packageType: "XPC!",
    minimumSystemVersion: "13.0",
    embedPath: "Contents/PlugIns/NimLookPreview.appex",
    infoPlistTemplate: "nimpacker/extension-info.plist"
  )
]
