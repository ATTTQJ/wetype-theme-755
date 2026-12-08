#!/usr/bin/env bash
set -euo pipefail

cd "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
group="${WETYPE_APP_GROUP:-}"
if [[ ! "$group" =~ ^group\.[A-Za-z0-9.-]+$ || "$group" == group.com.tencent.* ]]; then
  echo "Provide the signing team's App Group in WETYPE_APP_GROUP." >&2
  exit 2
fi

sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
mkdir -p dist
xcrun --sdk iphoneos clang \
  -target arm64-apple-ios15.1 -isysroot "$sdk" -fobjc-arc -fapplication-extension \
  -Wall -Wextra -Werror=return-type -O2 -dynamiclib \
  "-DWT_APP_GROUP=\"$group\"" \
  -Wl,-install_name,@rpath/WeTypeTheme.dylib \
  -framework Foundation -framework UIKit -framework QuartzCore -framework CoreGraphics \
  -framework CoreText -framework ImageIO -framework UniformTypeIdentifiers -framework AudioToolbox \
  Sources/*.m \
  -o dist/WeTypeTheme.dylib

xcrun lipo dist/WeTypeTheme.dylib -verify_arch arm64
xcrun otool -hv dist/WeTypeTheme.dylib | grep -q DYLIB
(cd dist && shasum -a 256 WeTypeTheme.dylib > SHA256.txt)
