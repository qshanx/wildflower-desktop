#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
export WILDFLOWER_MAC_VERSION="${1:?Usage: bash scripts/package-mac-update.sh VERSION BUILD}"
export WILDFLOWER_MAC_BUILD="${2:?Specify an increasing Mac build number}"
[[ "$WILDFLOWER_MAC_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ "$WILDFLOWER_MAC_BUILD" =~ ^[1-9][0-9]*$ ]]
export WILDFLOWER_SPARKLE_DIR="${WILDFLOWER_SPARKLE_DIR:-$root/artifacts/sparkle-2.11.0}"
export WILDFLOWER_NOTARY_PROFILE="${WILDFLOWER_NOTARY_PROFILE:-wildflower-desktop}"
if [[ -z "${WILDFLOWER_MAC_IDENTITY:-}" ]]; then
  identities="$(security find-identity -v -p codesigning | awk '/"Developer ID Application:/ {print $2}')"
  if [[ "$identities" =~ ^[[:xdigit:]]{40}$ ]]; then
    export WILDFLOWER_MAC_IDENTITY="$identities"
  fi
fi
: "${WILDFLOWER_MAC_IDENTITY:?Set WILDFLOWER_MAC_IDENTITY to a Developer ID Application identity}"
: "${WILDFLOWER_NOTARY_PROFILE:?Set WILDFLOWER_NOTARY_PROFILE to a notarytool Keychain profile}"
: "${WILDFLOWER_SPARKLE_DIR:?Specify the official Sparkle distribution directory}"
account="${WILDFLOWER_SPARKLE_ACCOUNT:-wildflower-desktop}"
if ! security find-identity -v -p codesigning | grep -F 'Developer ID Application:' | grep -Fq -- "$WILDFLOWER_MAC_IDENTITY"; then
  echo "The requested Developer ID Application identity is not available in Keychain." >&2
  exit 1
fi
xcrun notarytool history --keychain-profile "$WILDFLOWER_NOTARY_PROFILE" >/dev/null
WILDFLOWER_SPARKLE_PUBLIC_KEY="$("$WILDFLOWER_SPARKLE_DIR/bin/generate_keys" --account "$account" -p)"
export WILDFLOWER_SPARKLE_PUBLIC_KEY

out="$root/artifacts/macos-$WILDFLOWER_MAC_VERSION-$WILDFLOWER_MAC_BUILD"
test ! -e "$out"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
app="$stage/窗外.app"
# Keep the existing desktop app identity so WKWebView opens the same garden.
bash "$root/scripts/build-mac.sh" "$app" local.wildflower.pond

framework="$app/Contents/Frameworks/Sparkle.framework"
version="$framework/Versions/Current"
sign=(codesign --force --sign "$WILDFLOWER_MAC_IDENTITY" --options runtime --timestamp)
"${sign[@]}" "$version/XPCServices/Installer.xpc"
"${sign[@]}" --preserve-metadata=entitlements "$version/XPCServices/Downloader.xpc"
"${sign[@]}" "$version/Autoupdate"
"${sign[@]}" "$version/Updater.app"
"${sign[@]}" "$framework"
"${sign[@]}" "$app"
codesign --verify --deep --strict "$app"

ditto -c -k --keepParent "$app" "$stage/notarize.zip"
xcrun notarytool submit "$stage/notarize.zip" --keychain-profile "$WILDFLOWER_NOTARY_PROFILE" --wait
xcrun stapler staple "$app"
xcrun stapler validate "$app"
spctl --assess --type execute "$app"

mkdir "$stage/release"
archive="WildflowerDesktop-mac-$WILDFLOWER_MAC_VERSION-$WILDFLOWER_MAC_BUILD.zip"
ditto -c -k --keepParent "$app" "$stage/release/$archive"
"$WILDFLOWER_SPARKLE_DIR/bin/generate_appcast" --account "$account" --maximum-deltas 0 \
  --download-url-prefix https://github.com/qshanx/wildflower-desktop/releases/download/update-feed/ \
  -o "$stage/release/mac-appcast.xml" "$stage/release"
test -s "$stage/release/mac-appcast.xml"

dmg="$stage/release/WildflowerDesktop-mac-$WILDFLOWER_MAC_VERSION-$WILDFLOWER_MAC_BUILD.dmg"
bash "$root/scripts/package-mac-dmg.sh" "$app" "$dmg" 窗外
codesign --force --sign "$WILDFLOWER_MAC_IDENTITY" --timestamp "$dmg"
xcrun notarytool submit "$dmg" --keychain-profile "$WILDFLOWER_NOTARY_PROFILE" --wait
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
spctl --assess --type open --context context:primary-signature "$dmg"
mv "$stage/release" "$out"
printf 'Mac installer, update archive and appcast: %s\n' "$out"
