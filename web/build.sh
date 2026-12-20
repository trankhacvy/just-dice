#!/bin/sh
# Xuất bản web vào ../build/web: game Godot và duel.js.
set -e
cd "$(dirname "$0")"

GODOT="${GODOT:-godot}"
OUT=../build/web

mkdir -p "$OUT"
"$GODOT" --headless --path ../godot --import >/dev/null 2>&1
"$GODOT" --headless --path ../godot --export-release Web "../build/web/index.html"
# Khoá devnet của ví cấp tiền demo, không commit.
BANK=null
[ -f demo-bank.json ] && BANK="$(cat demo-bank.json)"

npx esbuild src/main.js --bundle --minify --format=iife --platform=browser \
  --define:global=window --define:DEMO_BANK_KEY="$BANK" --outfile="$OUT/duel.js"
