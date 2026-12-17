#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/check
swiftc src/AwakePolicy.swift src/KeepAwake.swift src/LidDisplay.swift src/PowerGuard.swift Tests/main.swift \
    -o build/check/AwakePolicyTests
build/check/AwakePolicyTests
