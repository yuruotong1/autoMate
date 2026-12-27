#!/bin/bash
# Build a local, ad-hoc signed evaluation zip from tracked source files only.
# No uploads. Developer models and the developer's Node executable are excluded.
set -euo pipefail
cd "$(dirname "$0")/.."
test "$(uname -m)" = arm64
unset NODE_OPTIONS NODE_PATH EMBEDDED_ROUTER LITERT_LIB
base="$PWD/assist/.build"
mkdir -p "$base"
stage=$(mktemp -d "$base/clean.XXXXXX")
trap 'rm -rf "$stage"' EXIT
export COPYFILE_DISABLE=1
runtime=node-v24.24.0-darwin-arm64
digest=a729e07b7a04780eaf657544ab0a6d6c25a64a06f835cbc4caf50d9fe4126e14
archive="$base/$runtime.tar.gz"
if [[ ! -f "$archive" ]]; then
    curl -fsSL --retry 2 "https://nodejs.org/dist/v24.24.0/$runtime.tar.gz" -o "$stage/node.tgz"
    printf '%s  %s\n' "$digest" "$stage/node.tgz" | shasum -a 256 -c -
    mv "$stage/node.tgz" "$archive"
fi
printf '%s  %s\n' "$digest" "$archive" | shasum -a 256 -c -
tar -xzf "$archive" -C "$stage"
export PATH="$stage/$runtime/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export NODE_NOTICE="$stage/$runtime/LICENSE" DEPENDENCY_NOTICE="$stage/Dependencies.txt"
export npm_config_cache="$base/npm-cache" npm_config_userconfig=/dev/null
mkdir "$stage/src" "$stage/unpacked"
git ls-files -z -- mac vendor assist tests LICENSE imgs/logo.png match.mjs studio-model.mjs |
    tar -cf - --null -T - | tar -xf - -C "$stage/src"
cd "$stage/src"
(cd assist && npm ci --ignore-scripts --omit=dev --no-audit --no-fund)
node mac/notices.mjs > "$DEPENDENCY_NOTICE"
node --test assist/test.mjs tests/steps.mjs
app="$stage/桐木.app"
bash mac/build.sh "$app"
zip="$stage/桐木-Mac-arm64.zip"
/usr/bin/ditto -c -k --keepParent --norsrc --noextattr --noacl "$app" "$zip"
/usr/bin/ditto -x -k "$zip" "$stage/unpacked"
copy="$stage/unpacked/桐木.app"
codesign --verify --deep --strict "$copy"
node mac/check-bundle.mjs "$copy"
(
    cd "$stage/unpacked"
    export PATH=/usr/bin:/bin
    cli="$copy/Contents/MacOS/Tongmu"
    "$cli" --test-bridge
    "$cli" --test-guidance
    "$cli" --test-writing "$stage/src/tests/writing-sample.json"
)
bash tests/watch.sh "$copy"
out=$(mktemp -d "$base/beta.XXXXXX")
mv "$zip" "$out/"
(cd "$out" && shasum -a 256 *.zip | tee SHA256.txt)
echo "PASS $out"
