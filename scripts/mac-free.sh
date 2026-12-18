#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
repo=qshanx/wildflower-desktop
version=${1:?version}
build=${2:?build}
mode=${3:---build}
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$build" =~ ^[1-9][0-9]*$ ]]
export WILDFLOWER_MAC_VERSION="$version" WILDFLOWER_MAC_BUILD="$build" WILDFLOWER_FREE_PREVIEW=1
export WILDFLOWER_SPARKLE_DIR="${WILDFLOWER_SPARKLE_DIR:-$PWD/artifacts/sparkle-2.11.0}"
bin="$WILDFLOWER_SPARKLE_DIR/bin"
account=wildflower-desktop
export WILDFLOWER_SPARKLE_PUBLIC_KEY="$("$bin/generate_keys" --account "$account" -p)"
tag="mac-free-$version-$build"
out="$PWD/artifacts/$tag"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
name="WildflowerDesktop-$tag"
if [[ "$mode" == --build ]]; then
  test ! -e "$out"
  app="$stage/窗外.app"
  bash scripts/build-mac.sh "$app" local.wildflower.meadow
  codesign --verify --deep --strict "$app"
  mkdir "$stage/dist"
  ditto -c -k --keepParent "$app" "$stage/dist/$name.zip"
  "$bin/generate_appcast" --account "$account" --maximum-deltas 0 --download-url-prefix "https://github.com/$repo/releases/download/$tag/" -o "$stage/dist/mac-appcast.xml" "$stage/dist"
  bash scripts/package-mac-dmg.sh "$app" "$stage/dist/$name.dmg" 窗外
  (cd "$stage/dist" && shasum -a 256 *.dmg *.zip mac-appcast.xml > SHA256SUMS.txt)
  mkdir -p artifacts
  mv "$stage/dist" "$out"
fi
[[ "$mode" == --build || "$mode" == --publish ]]
(cd "$out" && shasum -a 256 -c SHA256SUMS.txt)
signature=$(python3 - "$out/mac-appcast.xml" "$build" "https://github.com/$repo/releases/download/$tag/$name.zip" <<'PY'
import sys,xml.etree.ElementTree as E
item, = E.parse(sys.argv[1]).findall('./channel/item')
ns='{http://www.andymatuschak.org/xml-namespaces/sparkle}'
assert item.findtext(ns+'version')==sys.argv[2]
assert item.find('enclosure').get('url')==sys.argv[3]
print(item.find('enclosure').attrib[ns+'edSignature'])
PY
)
"$bin/sign_update" --account "$account" --verify "$out/$name.zip" "$signature"
[[ "$mode" == --publish ]] || exit 0
feed=mac-preview-feed
gh api "repos/$repo/releases" --paginate --jq '.[].tag_name' > "$stage/tags"
if grep -Fxq "$feed" "$stage/tags"; then
  gh release download "$feed" -R "$repo" -p mac-appcast.xml -D "$stage"
  python3 - "$stage/mac-appcast.xml" "$build" <<'PY'
import sys,xml.etree.ElementTree as E
assert int(sys.argv[2])>max(int(v.text) for v in E.parse(sys.argv[1]).iter('{http://www.andymatuschak.org/xml-namespaces/sparkle}version'))
PY
fi
if ! grep -Fxq "$tag" "$stage/tags"; then
  gh release create "$tag" -R "$repo" --target "$(git rev-parse HEAD)" --prerelease --latest=false --title "窗外 Mac $version 自动更新预览版" --notes "macOS 14+，Intel 和 Apple 芯片通用。下载 DMG，拖入应用程序后打开。临时签名，未经 Apple 公证，系统可能阻止首次启动。开启自动更新后接收同一预览通道的后续版本。" "$out/$name.dmg" "$out/$name.zip" "$out/SHA256SUMS.txt" "$out/mac-appcast.xml"
fi
gh release download "$tag" -R "$repo" -D "$stage/check"
(cd "$stage/check" && shasum -a 256 -c "$out/SHA256SUMS.txt")
if grep -Fxq "$feed" "$stage/tags"; then
  gh release upload "$feed" -R "$repo" "$out/mac-appcast.xml" --clobber
else
  gh release create "$feed" -R "$repo" --target "$(git rev-parse HEAD)" --prerelease --latest=false --title "窗外 Mac 预览更新源" --notes "Sparkle 自动更新清单，手动安装请在版本列表下载 DMG。" "$out/mac-appcast.xml"
fi
gh release download "$feed" -R "$repo" -p mac-appcast.xml -D "$stage/readback"
cmp "$out/mac-appcast.xml" "$stage/readback/mac-appcast.xml"
