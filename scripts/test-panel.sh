#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/check
swiftc src/ControlPanel.swift Tests/ControlPanelTests.swift -o build/check/ControlPanelTests
build/check/ControlPanelTests
