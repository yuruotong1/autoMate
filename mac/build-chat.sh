#!/bin/bash
set -euo pipefail
contents="$1"
mkdir -p "$contents/Frameworks" "$contents/MacOS"
lib="$contents/Frameworks/liblitert-lm.dylib"
cp "$LITERT_LIB" "$lib"
install_name_tool -id '@rpath/liblitert-lm.dylib' "$lib"
codesign --force -s - "$lib"
clang -O2 -Wall -target arm64-apple-macosx14.0 mac/chat.c "$lib" \
  -Wl,-rpath,@executable_path/../Frameworks -o "$contents/MacOS/LocalChat"
codesign --force -s - "$contents/MacOS/LocalChat"
