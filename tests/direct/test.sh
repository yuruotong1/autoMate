#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p assist/.build/cache
swiftc -D SKYCUA_DIRECT -swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path "$PWD/assist/.build/cache" \
  mac/{FloatPanel,Views,Voice,Microphone,LocalChecker}.swift mac/Direct/{Model,Actions,Assistant,LocalSpeech,Window,Setup,VoiceButton,Search}.swift tests/direct/Test.swift \
  -o assist/.build/direct-test
clips="$(mktemp -d "$PWD/assist/.build/voice-XXXXXX")"
trap 'python3 -c "import shutil,sys; shutil.rmtree(sys.argv[1])" "$clips"' EXIT
say -v Tingting -r 146 -o "$clips/action.aiff" '请点击取消按钮'
say -v Tingting -r 158 -o "$clips/news.aiff" '帮我搜一下新闻'
assist/.build/direct-test "$PWD/mac/Direct/skycua_worker.py" "$clips/action.aiff" "$clips/news.aiff"
