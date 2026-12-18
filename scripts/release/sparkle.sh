#!/bin/bash
set -euo pipefail
mkdir -p artifacts/sparkle-2.11.0
cd artifacts/sparkle-2.11.0
curl -fsSL --retry 3 https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-2.11.0.tar.xz -o tools.tar.xz
echo '34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e  tools.tar.xz' | shasum -a 256 -c -
tar -xf tools.tar.xz
