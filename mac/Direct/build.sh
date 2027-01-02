#!/bin/bash
# Direct local SkyCUA target. Reuses the autoMate microphone and speech implementation.
set -euo pipefail
cd "$(dirname "$0")/../.."
out="${1:-$PWD/assist/.build/桐木 SkyCUA.app}"
res="$out/Contents/Resources"
mkdir -p "$out/Contents/MacOS" "$res" assist/.build/cache
cp mac/Direct/Info.plist "$out/Contents/"
cp mac/Direct/skycua_worker.py LICENSE imgs/logo.png "$res/"
cp vendor/HotKey/LICENSE "$res/HotKey-LICENSE"
cp vendor/OpenQuack/LICENSE "$res/OpenQuack-LICENSE"
icons="$PWD/assist/.build/Direct.iconset"
mkdir -p "$icons"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" imgs/logo.png --out "$icons/icon_${size}x${size}.png" >/dev/null
  sips -z "$((size*2))" "$((size*2))" imgs/logo.png --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$res/autoMate.icns"
swiftc -O -D SKYCUA_DIRECT -swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path "$PWD/assist/.build/cache" \
  -file-prefix-map "$PWD"=. -debug-prefix-map "$PWD"=. \
  mac/{FloatPanel,Views,Voice,Microphone,LocalChecker}.swift vendor/HotKey/*.swift mac/Direct/*.swift -o "$out/Contents/MacOS/Tongmu"
xcrun strip -S "$out/Contents/MacOS/Tongmu"
/usr/bin/python3 mac/Direct/local-sign.py "$out"
codesign --verify --strict "$out"
