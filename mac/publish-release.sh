#!/bin/bash
# Publish immutable assets first, then move the independent update feed forward.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:?Usage: publish-release.sh PACKAGE_DIRECTORY PRIVATE_KEY_FILE [REPOSITORY]}"
key="${2:?Private key file required}"
repository="${3:-yuruotong1/autoMate}"
stage=$(mktemp -d "${TMPDIR:-/tmp}/automate-publish.XXXXXX")
trap 'rm -rf "$stage"' EXIT
sparkle=$(bash mac/sparkle.sh)
"$sparkle/bin/sign_update" --ed-key-file "$key" --verify "$out/appcast.xml"
parent=""
if git ls-remote --exit-code --heads origin refs/heads/desktop-updates > "$stage/ref"; then
 git fetch --no-tags origin refs/heads/desktop-updates
 parent=$(git rev-parse FETCH_HEAD)
 git show "$parent:appcast.xml" > "$stage/previous.xml"
 # Also prevents accidentally rotating the key and stranding installed clients.
 "$sparkle/bin/sign_update" --ed-key-file "$key" --verify "$stage/previous.xml"
 python3 mac/update_feed.py newer "$out/appcast.xml" "$stage/previous.xml"
else
 status=$?
 [[ "$status" == 2 ]] || exit "$status"
fi
tag=$(node -p 'JSON.parse(require("fs").readFileSync(process.argv[1])).tag' "$out/release.json")
archive=$(node -p 'JSON.parse(require("fs").readFileSync(process.argv[1])).archive' "$out/release.json")
assets=("$out/$archive" "$out/appcast.xml" "$out/SHA256SUMS")
if [[ -f "$out/windows.json" ]]; then
 win=$(node -p 'require("./windows/updates.cjs").installerName(JSON.parse(require("fs").readFileSync(process.argv[1])))' "$out/windows.json")
 assets+=("$out/$win" "$out/windows.json")
 python3 mac/update_feed.py downloads "$out/appcast.xml" "$out/windows.json" "$repository" > "$stage/README.md"
fi
gh release create "$tag" "${assets[@]}" \
 --repo "$repository" --target "$(git rev-parse HEAD)" --draft --prerelease --latest=false \
 --title "桐木 ${tag#desktop-v} · 试用版" --notes-file "$out/release-notes.txt"
# Confirm the uploaded archive is complete before it becomes an available update.
gh release download "$tag" --repo "$repository" --pattern "$archive" --dir "$stage/assets"
cmp "$out/$archive" "$stage/assets/$archive"
if [[ -f "$out/windows.json" ]]; then
 gh release download "$tag" --repo "$repository" --pattern "$win" --dir "$stage/assets"
 cmp "$out/$win" "$stage/assets/$win"
fi
gh release edit "$tag" --repo "$repository" --draft=false --prerelease --latest=false

# An isolated index keeps the source checkout intact and preserves any other feed files.
export GIT_INDEX_FILE="$stage/index"
# macOS Bash 3.2 treats an empty array as unset under nounset.
set --
if [[ -n "$parent" ]]; then
 git read-tree "$parent"
 set -- -p "$parent"
else
 git read-tree --empty
fi
blob=$(git hash-object -w "$out/appcast.xml")
git update-index --add --cacheinfo "100644,$blob,appcast.xml"
if [[ -f "$out/windows.json" ]]; then
 win_blob=$(git hash-object -w "$out/windows.json")
 git update-index --add --cacheinfo "100644,$win_blob,windows.json"
 page_blob=$(git hash-object -w "$stage/README.md")
 git update-index --add --cacheinfo "100644,$page_blob,README.md"
fi
tree=$(git write-tree)
commit=$(git -c user.name='github-actions[bot]' -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
 commit-tree "$tree" "$@" -m "Publish $tag")
# Never force: a concurrent change must fail instead of replacing a newer feed.
git push origin "$commit:refs/heads/desktop-updates"
printf 'Published https://github.com/%s/releases/tag/%s\n' "$repository" "$tag"
