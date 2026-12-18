#!/bin/bash
set -euo pipefail
export WILDFLOWER_MAC_VERSION="$V" WILDFLOWER_MAC_BUILD="$BUILD" WILDFLOWER_FREE_PREVIEW=1
export WILDFLOWER_SPARKLE_DIR="${WILDFLOWER_SPARKLE_DIR:-$PWD/artifacts/sparkle-2.11.0}"
export WILDFLOWER_SPARKLE_PUBLIC_KEY='xSJG+GMJLKeQ0pE46pbBH7Pz0Zzxd+DZk700+x8DaaU='
mkdir mac
app="$PWD/artifacts/current/窗外.app"
name="WildflowerDesktop-mac-free-$V-$BUILD"
bash scripts/build-mac.sh "$app" local.wildflower.meadow
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" "mac/$name.zip"
bash scripts/package-mac-dmg.sh "$app" "$PWD/mac/$name.dmg" 窗外
