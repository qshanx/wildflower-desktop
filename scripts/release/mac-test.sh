#!/bin/bash
# Run in a disposable, logged-in macOS CI session only.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted ]]
bin="$PWD/artifacts/sparkle-2.11.0/bin"
old="WildflowerDesktop-mac-free-$MAC-$OLD.zip"
new="WildflowerDesktop-mac-free-$V-$BUILD.zip"
gh release download "mac-free-$MAC-$OLD" -p "$old" -D mac
ditto -x -k "mac/$old" before
ditto -x -k "mac/$new" after
"$bin/BinaryDelta" create before/窗外.app after/窗外.app test.delta
"$bin/BinaryDelta" apply before/窗外.app restored.app test.delta
diff --no-dereference -qr after/窗外.app restored.app
codesign --verify --deep --strict restored.app
[[ $(stat -f %z test.delta) -lt $(stat -f %z "mac/$new") ]]
mv test.delta "mac/WildflowerDesktop-mac-free-$V-$BUILD-from-$OLD.delta"
export MEADOW_CAPTURE="$RUNNER_TEMP/garden.png"
before/窗外.app/Contents/MacOS/Meadow --smoke | grep 'WebKit passed'
restored.app/Contents/MacOS/Meadow --restore | grep 'WebKit passed'
xcrun swiftc -swift-version 5 -D LIBRARY_TEST src/macos/{Meadow,Library,WallpaperMedia,WallpaperDownload}.swift tests/MacLocalMedia.swift -o "$RUNNER_TEMP/check-media"
"$RUNNER_TEMP/check-media" restored.app/Contents/Resources
xcrun swiftc -swift-version 5 src/macos/WallpaperDownload.swift tests/WallpaperDownloadTests.swift -o "$RUNNER_TEMP/check-download"
"$RUNNER_TEMP/check-download"
