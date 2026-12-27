#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p assist/.build
bin=$(mktemp -d "$PWD/assist/.build/workspace.XXXXXX")
trap 'rm -rf "$bin"' EXIT
swiftc -swift-version 5 -module-cache-path "$PWD/assist/.build/cache" mac/WorkReview.swift mac/WorkFields.swift mac/WorkLedger.swift mac/TaskIntent.swift mac/WorkMinutes.swift tests/workspace.swift -o "$bin/check"
"$bin/check"
