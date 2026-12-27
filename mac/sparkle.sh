#!/bin/bash
# Pinned official binary distribution. stdout is the verified distribution path.
set -euo pipefail
cd "$(dirname "$0")/.."
version=2.11.1
checksum=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98
cache="$PWD/assist/.build/sparkle/$version"
if [[ ! -f "$cache/.verified-$checksum" ]]; then
 mkdir -p "$(dirname "$cache")"
 stage=$(mktemp -d "$(dirname "$cache")/download.XXXXXX")
 trap 'rm -rf "$stage"' EXIT
 curl --fail --location --retry 3 --proto '=https' --tlsv1.2 \
  "https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz" -o "$stage/sparkle.tar.xz"
 printf '%s  %s\n' "$checksum" "$stage/sparkle.tar.xz" | shasum -a 256 -c - >&2
 mkdir "$stage/dist"
 tar -xJf "$stage/sparkle.tar.xz" -C "$stage/dist"
 touch "$stage/dist/.verified-$checksum"
 rm -rf "$cache"
 mv "$stage/dist" "$cache"
fi
printf '%s\n' "$cache"
