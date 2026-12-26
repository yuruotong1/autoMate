#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -m)" != "arm64" ]] || [[ "$(node -p 'process.arch')" != "arm64" ]]; then echo "Requires Apple Silicon and arm64 Node" >&2; exit 1; fi
node -e 'if (+process.versions.node.split(".")[0]<22) throw Error("Node 22+ required")'
if [ ! -d assist/node_modules ]; then (cd assist && npm ci --ignore-scripts --no-audit --no-fund); fi
out="${1:-$PWD/assist/.build/桐木.app}"
mkdir -p "$out/Contents/MacOS" "$out/Contents/Resources/assist/.build/data"
res="$out/Contents/Resources"
cp imgs/logo.png "$res/logo.png"
icons="$PWD/assist/.build/autoMate.iconset"
mkdir -p "$icons"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" imgs/logo.png --out "$icons/icon_${size}x${size}.png" >/dev/null
  sips -z "$((size*2))" "$((size*2))" imgs/logo.png --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
# Pack the PNG representations as ICNS chunks (also works on headless builders).
node --input-type=module - "$icons" "$res/autoMate.icns" <<'ICNS'
import {readFileSync,writeFileSync} from 'node:fs'
import {join} from 'node:path'
const [folder,target]=process.argv.slice(2)
function chunk(id,data){
  const header=Buffer.alloc(8)
  header.write(id)
  header.writeUInt32BE(8+data.length,4)
  return Buffer.concat([header,data])
}
const items=['icp4','icp5','ic07','ic08','ic09','ic11','ic12','ic13','ic14','ic10']
const images=items.map((id,i)=>{
  const size=[16,32,128,256,512][i%5]
  const file='icon_'+size+'x'+size+(i>=5?'@2x':'')+'.png'
  return chunk(id,readFileSync(join(folder,file)))
})
writeFileSync(target,chunk('icns',Buffer.concat(images)))
ICNS
cp LICENSE "$res/LICENSE"
cp vendor/HotKey/LICENSE "$res/HotKey-LICENSE"
cp vendor/OpenQuack/LICENSE "$res/OpenQuack-LICENSE"
cp mac/Info.plist "$out/Contents/"
node --input-type=module -e "import {DEFAULTS} from './studio-model.mjs';console.log(JSON.stringify(DEFAULTS))" > "$res/samples.json"
cp match.mjs studio-model.mjs "$res/"
cp assist/{hub,desktop,vision}.mjs assist/package.json "$res/assist/"
cp -R assist/guides "$res/assist/"
for code in chi_sim eng; do
 cp "assist/node_modules/@tesseract.js-data/$code/4.0.0_best_int/$code.traineddata.gz" "$res/assist/.build/data/"
done
if [ ! -e "$res/assist/node_modules" ]; then
 mkdir -p "$res/assist/node_modules"
 /usr/bin/rsync -a --exclude='.bin' --exclude='*.traineddata.gz' assist/node_modules/ "$res/assist/node_modules/"
fi
if [ ! -e "$out/Contents/MacOS/node" ]; then cp "$(command -v node)" "$out/Contents/MacOS/node";fi
swiftc -swift-version 5 -module-cache-path "$PWD/assist/.build/cache" -target arm64-apple-macosx14.0 mac/*.swift vendor/HotKey/*.swift -o "$out/Contents/MacOS/Tongmu"
codesign --force -s - "$out/Contents/MacOS/node"
codesign --force -s - "$out"
codesign --verify --deep --strict "$out"
"$out/Contents/MacOS/Tongmu" --test-bridge
