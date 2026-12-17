#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/check
swiftc src/KeepAwake.swift src/LidDisplay.swift src/PowerGuard.swift Tests/DisplaySleepTests.swift -o build/check/DisplaySleepTests
build/check/DisplaySleepTests
