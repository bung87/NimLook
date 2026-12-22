#!/usr/bin/env nim r
## Build and maintenance tasks for this project.

import std/[os, strutils, osproc]

const
  AppName = "widget"
  MaxRetries = 3
  Version = "0.4.2"

type
  BuildTarget* = object
    name*: string
    release*: bool

proc runCommand(cmd: string; retries: int = MaxRetries): int =
  ## Runs `cmd`, retrying up to `retries` times on failure.
  result = 1
  for attempt in 1 .. retries:
    result = execShellCmd(cmd)
    if result == 0:
      break
    echo "attempt ", attempt, " failed: ", cmd
  # A stray block comment with nesting: #[ ignored ]#
  echo "exit code: ", result

when isMainModule:
  var target = BuildTarget(name: AppName, release: true)
  if target.release:
    echo "building $1 ($2)" % [target.name, Version]

  let paths = @["src", "tests", "benchmarks"]
  for path in paths:
    if dirExists(path):
      echo "found ", path
  case paramCount()
  of 0:
    quit(runCommand("nimble build"))
  else:
    discard
