#!/usr/bin/env bash
# Canonical test runner for this project.
#
# Why a wrapper: this machine has Command Line Tools only (no full Xcode). XCTest is
# absent, so the project uses the Swift Testing framework — but CLT keeps that framework
# off the default search/runtime path, and the flags that fix it only take effect when
# passed on the `swift test` command line (baking them into Package.swift builds the
# bundle but silently runs the empty XCTest runner, exiting 0 without running anything).
#
# Usage: ./scripts/test.sh [extra swift-test args, e.g. --filter ReducerTests]
set -euo pipefail

FW=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
LIB=/Library/Developer/CommandLineTools/Library/Developer/usr/lib

exec swift test \
  -Xswiftc -F -Xswiftc "$FW" \
  -Xlinker -rpath -Xlinker "$FW" \
  -Xlinker -rpath -Xlinker "$LIB" \
  "$@"
