#!/bin/bash
# Create Finder layout without opening Finder, automating the desktop or
# requiring Accessibility permissions. Only a private temporary volume is mounted.
set -euo pipefail
cd "$(dirname "$0")"
mode=${1:?beta or release}
app=${2:?absolute app path}
output=${3:?absolute dmg path}
base=${4:?absolute build directory}
[[ "$mode" == beta || "$mode" == release ]]
[[ "$app" == /* && "$output" == /* && "$base" == /* && ! -e "$output" ]]
stage=$(mktemp -d "$base/disk.XXXXXX")
volume="$stage/mount"
cleanup() {
    if [[ -d "$volume" && "$(stat -f %d "$volume")" != "$(stat -f %d "$stage")" ]]; then
        diskutil eject "$volume" || { echo "Temporary image still mounted at $volume" >&2; return 1; }
    fi
    rm -rf "$stage"
}
trap cleanup EXIT
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
mkdir "$stage/tmp"
export TMPDIR="$stage/tmp" PIP_DISABLE_PIP_VERSION_CHECK=1 PIP_NO_CACHE_DIR=1
# Build-only dependencies; never install into the system Python or the app.
cat > "$stage/requirements.txt" <<'EOF'
ds-store==1.3.1 --hash=sha256:fbacbb0bd5193ab3e66e5a47fff63619f15e374ffbec8ae29744251a6c8f05b5
mac-alias==2.2.2 --hash=sha256:504ab8ac546f35bbd75ad014d6ad977c426660aa721f2cd3acf3dc2f664141bd
EOF
python3 -I -m venv "$stage/env"
python="$stage/env/bin/python3"
wheels="$base/layout-wheels"
mkdir -p "$wheels"
if [[ ! -f "$wheels/ds_store-1.3.1-py3-none-any.whl" || ! -f "$wheels/mac_alias-2.2.2-py3-none-any.whl" ]]; then
    "$python" -I -m pip download --only-binary=:all: --require-hashes -r "$stage/requirements.txt" --dest "$wheels"
fi
"$python" -I -m pip install --no-index --only-binary=:all: --find-links "$wheels" --require-hashes -r "$stage/requirements.txt"
swift -module-cache-path "$base/cache" Background.swift "$stage/install.tiff" "$mode" "$version"
image="$stage/working.dmg"
hdiutil create -size 320m -fs HFS+ -volname 桐木 "$image"
hdiutil attach -nobrowse -noautoopen -mountpoint "$volume" "$image"
[[ "$(stat -f %d "$volume")" != "$(stat -f %d "$stage")" ]]
ditto --norsrc --noextattr --noacl "$app" "$volume/桐木.app"
ln -s /Applications "$volume/Applications"
mkdir "$volume/.background"
cp "$stage/install.tiff" "$volume/.background/install.tiff"
"$python" -I - "$volume" <<'PY'
from ds_store import DSStore
from mac_alias import Alias, Bookmark
from mac_alias.bookmark import URL,kBookmarkVolumePath,kBookmarkVolumeURL
from urllib.parse import quote
from pathlib import Path
import sys
folder=Path(sys.argv[1])
bg=str(folder/'.background'/'install.tiff')
alias=Alias.for_file(bg)
bookmark=Bookmark.for_file(bg)
# Keep the on-volume file IDs. Replace the builder's temporary mount point.
mount='/Volumes/桐木'
alias.volume.posix_path=mount.encode()
bookmark[kBookmarkVolumePath]=mount
bookmark[kBookmarkVolumeURL]=URL('file://'+quote(mount))
with DSStore.open(str(folder/'.DS_Store'),'w+') as store:
    store['.']['vSrn']=('long',1)
    store['.']['icvl']=(b'type',b'icnv')
    store['.']['bwsp']=dict(WindowBounds='{{160, 140}, {620, 350}}',ShowStatusBar=False,
        ShowToolbar=False,ShowSidebar=False,ContainerShowSidebar=False,ShowPathbar=False,
        ShowTabView=False,PreviewPaneVisibility=False,SidebarWidth=0)
    store['.']['icvp']=dict(viewOptionsVersion=1,backgroundType=2,backgroundImageAlias=alias.to_bytes(),
        backgroundColorRed=1.,backgroundColorGreen=1.,backgroundColorBlue=1.,
        gridOffsetX=0.,gridOffsetY=0.,gridSpacing=100.,arrangeBy='none',
        showIconPreview=True,showItemInfo=False,labelOnBottom=True,textSize=14.,
        iconSize=106.,scrollPositionX=0.,scrollPositionY=0.)
    store['.']['pBBk']=bookmark
    store['桐木.app']['Iloc']=(158,182)
    store['Applications']['Iloc']=(462,182)
PY
diskutil eject "$volume"
hdiutil convert "$image" -format UDZO -o "$output"
hdiutil verify "$output"
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$volume" "$output"
[[ "$(readlink "$volume/Applications")" == /Applications ]]
cmp "$stage/install.tiff" "$volume/.background/install.tiff"
"$python" -I - "$volume" <<'PY'
from ds_store import DSStore
from mac_alias.bookmark import kBookmarkVolumePath
from pathlib import Path
import sys
root=Path(sys.argv[1])
assert sorted(p.name for p in root.iterdir() if not p.name.startswith('.'))==['Applications','桐木.app']
store=root/'.DS_Store'
for encoding in ('utf-8','utf-16le','utf-16be'):
    assert str(Path.home()).encode(encoding) not in store.read_bytes()
with DSStore.open(str(store),'r') as s:
    assert s['桐木.app']['Iloc']==(158,182) and s['Applications']['Iloc']==(462,182)
    assert s['.']['icvp']['backgroundType']==2
    assert s['.']['pBBk'][kBookmarkVolumePath]=='/Volumes/桐木'
PY
bash verify.sh "$mode" "$volume/桐木.app"
diff -qr "$app" "$volume/桐木.app"
if [[ "$mode" == release ]]; then xcrun stapler validate "$volume/桐木.app"; fi
diskutil eject "$volume"
echo 'PASS read-only disk image, Finder metadata, Applications link and app contents'
