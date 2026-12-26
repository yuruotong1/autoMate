#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:-$PWD/assist/.build/桐木.app}"
tmp="$(mktemp -d "$PWD/assist/.build/replay.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
bin="$tmp/Replay.app/Contents/MacOS"
mkdir -p "$bin"
ln -s "$app/Contents/Resources" "$bin/../Resources"
ln -s "$app/Contents/MacOS/node" "$bin/node"
swiftc -swift-version 5 -O -module-cache-path "$PWD/assist/.build/cache" -target arm64-apple-macosx14.0 mac/{WatchPolicy,Capture,Marker,LocalChecker}.swift tests/main.swift -o "$bin/Replay"
"$bin/Replay"
