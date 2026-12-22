# Package: NimLook
version       = "0.1.0"
author        = "NimLook contributors"
description   = "Native macOS Quick Look previews for Nim configuration and package files"
license       = "MIT"
srcDir        = "src"
bin           = @["nimlook"]
skipDirs      = @["tests", "tools", "docs", "nimpacker", "resources", "scripts", "build", "dist"]

requires "nim >= 2.0.0"
requires "darwin >= 0.2.4"
