# Project-wide Nim configuration.
#
# NimPacker's universal macOS build invokes `nim ... --cpu:amd64` and
# `--cpu:arm64`; clang then still targets host slices unless given an explicit
# -arch. Pass the slice architecture matching the Nim target so a universal
# build works on either an Apple Silicon or an Intel host. Other targets are
# left untouched.
when defined(macosx):
  when defined(amd64):
    switch("passC", "-arch")
    switch("passC", "x86_64")
    switch("passL", "-arch")
    switch("passL", "x86_64")
  elif defined(arm64):
    switch("passC", "-arch")
    switch("passC", "arm64")
    switch("passL", "-arch")
    switch("passL", "arm64")
# begin Nimble config (version 2)
when withDir(thisDir(), system.fileExists("nimble.paths")):
  include "nimble.paths"
# end Nimble config
