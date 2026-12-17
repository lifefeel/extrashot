#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/check
clang -fobjc-arc -c src/VirtualDisplay.m -o build/check/VirtualDisplay.o
swiftc -import-objc-header src/VirtualDisplay.h build/check/VirtualDisplay.o \
    src/AwakePolicy.swift src/KeepAwake.swift src/LidDisplay.swift src/PowerGuard.swift Tests/main.swift \
    -o build/check/AwakePolicyTests
build/check/AwakePolicyTests
