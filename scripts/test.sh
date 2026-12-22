#!/bin/bash
# Run the platform-neutral unit tests for the preview core and document model.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
mkdir -p build
nim c -r --hints:off --path:src -o:build/test_core tests/test_core.nim
