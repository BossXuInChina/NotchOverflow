#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
swiftc CollapseLayout.swift Tests/CollapseLayoutTests.swift -o build/layout-tests
build/layout-tests
swiftc -parse-as-library Tests/BoneMenuTests.swift -o build/menu-tests
build/menu-tests
