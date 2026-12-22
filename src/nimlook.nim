## NimLook application entry point (Contents/MacOS/nimlook in the app bundle).
## All behavior lives in nimlook/app/main.nim.

import nimlook/app/main

when isMainModule:
  runApplication()
