#!/bin/sh
# Xuất bản web vào ../build/web: game Godot và duel.js.
set -e
cd "$(dirname "$0")"

GODOT="${GODOT:-godot}"
OUT=../build/web

mkdir -p "$OUT"
"$GODOT" --headless --path ../godot --import >/dev/null 2>&1
"$GODOT" --headless --path ../godot --export-release Web "../build/web/index.html"
npx esbuild src/main.js --bundle --minify --format=iife --platform=browser \
  --define:global=window --outfile="$OUT/duel.js"

# See src/engine.js.
gzip -9 -n -c "$OUT/index.wasm" > "$OUT/index.wasm.bin"
rm "$OUT/index.wasm"
