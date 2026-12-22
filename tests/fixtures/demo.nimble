# Package

version       = "0.4.2"
author        = "Ada Example"
description   = "A small Nimble package used to exercise NimLook previews"
license       = "MIT"
srcDir        = "src"
bin           = @["widget"]

# Dependencies

requires "nim >= 2.0.0"
requires "https://github.com/nim-lang/checksums >= 0.2.0"

when defined(windows):
  requires "winim >= 5.0.0"

task test, "Run the test suite":
  exec "nim c -r tests/test_widget.nim"

task docs, "Build the documentation":
  let flags = """--project --outdir:docs"""
  exec "nim doc " & flags & " src/widget.nim"
