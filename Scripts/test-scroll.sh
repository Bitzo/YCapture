#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -module-cache-path "$PWD/.build/manifest-modules" \
  Sources/YuCap/ScrollStitcher.swift Tests/ScrollStitcherTests.swift \
  -o .build/test-scroll
.build/test-scroll
