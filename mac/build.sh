#!/bin/bash
# Builds out/Claudi.app. Needs macOS 26 on Apple silicon and Xcode 26 or its command line tools.
#   ./build.sh            build
#   ./build.sh install    build, put it in ~/Applications and open it
#   CLAUDI_SIGN="name of your certificate" ./build.sh …    sign with it, so macOS remembers the permissions between builds
set -euo pipefail
cd "$(dirname "$0")"
app=out/Claudi.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
target=arm64-apple-macos26.0
clang -c -fobjc-arc -O2 -target $target Sources/Catch.m -o out/catch.o
swiftc -O -wmo -num-threads "$(sysctl -n hw.ncpu)" -swift-version 5 -target $target -import-objc-header Sources/Catch.h Sources/*.swift out/catch.o -o "$app/Contents/MacOS/Claudi" 2> out/build.err \
  || { grep -E "error:" out/build.err | sort -u | head -40; exit 1; }
cp Info.plist "$app/Contents/"
cp -R Resources/. "$app/Contents/Resources/"
codesign --force --options runtime --entitlements ent.plist --sign "${CLAUDI_SIGN:--}" "$app"
codesign --verify --strict "$app"
echo "built $PWD/$app"
if [ "${1:-}" = install ]; then
  if pgrep -x Claudi >/dev/null; then echo "Claudi is running. Quit it and run this again."; exit 1; fi
  mkdir -p ~/Applications
  rm -rf ~/Applications/Claudi.app
  cp -R "$app" ~/Applications/
  open ~/Applications/Claudi.app
fi
