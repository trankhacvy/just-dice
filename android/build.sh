#!/bin/sh
# Builds a debug APK into ../build/android: the chain client, its plugin, then the game.
set -e
cd "$(dirname "$0")"

GODOT="${GODOT:-godot}"
OUT=../build/android
ADDON=../godot/addons/dice_chain/bin

(cd ../web && npx esbuild src/android.js --bundle --minify --format=iife --platform=browser \
  --define:global=window --outfile=../android/src/main/assets/chain/duel.js)

./gradlew --quiet assembleRelease
mkdir -p "$ADDON" "$OUT"
cp build/outputs/aar/dice-chain-release.aar "$ADDON/dice-chain.aar"

"$GODOT" --headless --path ../godot --import >/dev/null 2>&1
"$GODOT" --headless --path ../godot --install-android-build-template \
  --export-debug Android ../build/android/dice-duel.apk
