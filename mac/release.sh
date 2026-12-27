#!/bin/bash
# --check never uploads. Only an explicit --notarize submits distribution
# artifacts to Apple's notary service. No mode publishes a GitHub release.
set -euo pipefail
cd "$(dirname "$0")/.."
unset NODE_OPTIONS NODE_PATH EMBEDDED_ROUTER LITERT_LIB
[[ "$(uname -m)" == arm64 ]] || { echo "Requires Apple Silicon" >&2; exit 1; }
[[ $# -le 1 ]] || exit 64
action=${1:---check}
mode=beta
identity=-
timestamp=--timestamp=none
case "$action" in
    --beta) ;;
    --check|--notarize)
        mode=release
        xcrun --find notarytool
        xcrun --find stapler
        command -v syspolicy_check
        # Match a valid Developer ID Application identity exactly. Avoid
        # choosing a different team or falling back to development signing.
        identity=$(security find-identity -v -p codesigning | python3 -I -c '
import sys,re,os
matches=re.findall(r"^\s*\d+\) ([A-Fa-f0-9]{40}) \"Developer ID Application: .+ \(([A-Z0-9]{10})\)\"\s*$",sys.stdin.read(),re.M)
wanted=os.getenv("TONGMU_SIGN_ID","").upper()
if wanted: matches=[pair for pair in matches if pair[0].upper()==wanted]
if not matches: raise SystemExit("No matching valid Developer ID Application identity with private key.")
if len(matches)!=1: raise SystemExit("Multiple identities. Select one via TONGMU_SIGN_ID (certificate fingerprint).")
print(*matches[0])')
        export TONGMU_TEAM_ID=${identity##* }
        identity=${identity%% *}
        timestamp=--timestamp
        : "${TONGMU_NOTARY_PROFILE:?Set the name of an existing notarytool keychain profile}"
        echo "PASS local distribution prerequisites (notary credentials not tested)"
        if [[ "$action" == --check ]]; then exit 0; fi
        git diff --quiet HEAD -- || { echo 'Commit tracked changes before notarizing' >&2; exit 1; }
        ;;
    *) echo "Usage: bash mac/release.sh [--check|--beta|--notarize]" >&2; exit 64;;
esac

base="$PWD/assist/.build"
mkdir -p "$base"
stage=$(mktemp -d "$base/clean.XXXXXX")
cleanup() {
    # Running the self-tests can register temporary builds as installed apps.
    local registry=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    local candidate
    for candidate in "$stage/桐木.app" "$stage/unpacked/桐木.app"; do
        if [[ -x "$registry" && -d "$candidate" ]]; then
            "$registry" -u "$candidate" >/dev/null 2>&1 || true
        fi
    done
    rm -rf "$stage"
}
trap cleanup EXIT
export COPYFILE_DISABLE=1
revision=$(git rev-parse HEAD)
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
files=(mac vendor assist tests LICENSE imgs/logo.png match.mjs studio-model.mjs)
if [[ "$mode" == release ]]; then
    git archive "$revision" -- "${files[@]}" | tar -xf - -C "$stage/src"
else
    git ls-files -z -- "${files[@]}" | tar -cf - --null -T - | tar -xf - -C "$stage/src"
fi
cd "$stage/src"
(cd assist && npm ci --ignore-scripts --omit=dev --no-audit --no-fund)
node mac/notices.mjs > "$DEPENDENCY_NOTICE"
node --test assist/test.mjs tests/steps.mjs
bash tests/workspace.sh
bash tests/center.sh
bash tests/tryout.sh | tee "$stage/tryout.log"
trial=$(sed -n 's/^PASS \(.*\/verified\.[^/]*\)$/\1/p' "$stage/tryout.log")
[[ "$trial" == "$stage/src/assist/.build/verified."?????? && -f "$trial/桐木试用材料.zip" ]]
app="$stage/桐木.app"
bash mac/build.sh "$app"
# Sign inside out. Never grant the main app the helper's JIT exception.
codesign --force --sign "$identity" "$timestamp" --options runtime --identifier local.tongmu.mini.node \
    --entitlements mac/distribution/allow-jit.plist "$app/Contents/MacOS/node"
codesign --force --sign "$identity" "$timestamp" --options runtime \
    --entitlements mac/distribution/audio-input.plist "$app"
bash mac/distribution/verify.sh "$mode" "$app"
node mac/check-bundle.mjs "$app"

notarize() {
    local artifact="$1" target="$2" label="$3" job result
    [[ "$action" == --notarize && "$mode" == release && "$identity" != - ]] || exit 1
    xcrun notarytool submit "$artifact" --keychain-profile "$TONGMU_NOTARY_PROFILE" --no-wait --output-format json > "$audit/$label-submit.json"
    job=$(plutil -extract id raw "$audit/$label-submit.json")
    echo "Submitted $label · $job"
    if ! xcrun notarytool wait "$job" --keychain-profile "$TONGMU_NOTARY_PROFILE" --timeout 30m --output-format json > "$audit/$label-result.json"; then
        echo "Check the existing submission $job before retrying. See $audit" >&2
        return 1
    fi
    result=$(plutil -extract status raw "$audit/$label-result.json")
    if [[ "$result" != Accepted ]]; then
        xcrun notarytool log "$job" --keychain-profile "$TONGMU_NOTARY_PROFILE" "$audit/$label-log.json" || true
        echo "Notarization $result. See $audit" >&2
        return 1
    fi
    xcrun stapler staple "$target"
    xcrun stapler validate "$target"
}
zip_app() {
    ditto -c -k --keepParent --norsrc --noextattr --noacl "$app" "$1"
}
zip="$stage/桐木-Mac-arm64.zip"
image="$stage/桐木-Mac-arm64.dmg"
if [[ "$mode" == release ]]; then
    audit=$(mktemp -d "$base/notary.XXXXXX")
    echo "$revision" > "$audit/revision.txt"
    echo "Notary records: $audit"
    zip_app "$stage/submission.zip"
    notarize "$stage/submission.zip" "$app" application
fi
zip_app "$zip"
ditto -x -k "$zip" "$stage/unpacked"
copy="$stage/unpacked/桐木.app"
bash mac/distribution/verify.sh "$mode" "$copy"
node mac/check-bundle.mjs "$copy"
(
    cd "$stage/unpacked"
    export PATH=/usr/bin:/bin
    cli="$copy/Contents/MacOS/Tongmu"
    "$cli" --test-bridge
    "$cli" --test-guidance
    "$cli" --test-writing "$stage/src/tests/writing-sample.json"
    "$cli" --test-voice
)
bash tests/watch.sh "$copy"
if [[ "$mode" == release ]]; then
    xcrun stapler validate "$copy"
    syspolicy_check distribution "$copy"
fi
bash mac/distribution/image.sh "$mode" "$copy" "$image" "$base"
if [[ "$mode" == release ]]; then
    codesign --force --timestamp -s "$identity" -i local.tongmu.mini.disk "$image"
    notarize "$image" "$image" disk
    codesign --verify --strict "$image"
    spctl --assess --type open --context context:primary-signature --verbose "$image"
    hdiutil verify "$image"
fi
out=$(mktemp -d "$base/$mode.XXXXXX")
mv "$zip" "$image" "$trial/桐木试用材料.zip" "$out/"
(cd "$out" && shasum -a 256 *.zip *.dmg | tee SHA256.txt)
echo "PASS $out"
