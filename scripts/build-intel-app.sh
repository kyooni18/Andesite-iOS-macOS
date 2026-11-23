#!/bin/bash
# Builds an Intel (x86_64) Andesite.app for macOS 26+ and packages it as a zip.
# The project's default deployment target (macOS 27) excludes Intel Macs, so it is overridden here.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED="$ROOT/build/IntelApp"
OUT="$ROOT/build/Intel"
APP_SRC="$DERIVED/Build/Products/Release/Andesite.app"

cd "$ROOT"
rm -rf "$DERIVED"
xcodebuild -project AndesiteApp.xcodeproj -scheme Andesite -configuration Release \
  -destination 'generic/platform=macOS' \
  ARCHS=x86_64 ONLY_ACTIVE_ARCH=NO MACOSX_DEPLOYMENT_TARGET=26.0 \
  -derivedDataPath "$DERIVED" CODE_SIGNING_ALLOWED=NO build

mkdir -p "$OUT"
rm -rf "$OUT/Andesite.app"
cp -R "$APP_SRC" "$OUT/Andesite.app"

# Ad-hoc sign so the bundle is internally consistent (not notarized).
codesign --force --deep --sign - "$OUT/Andesite.app"

lipo -info "$OUT/Andesite.app/Contents/MacOS/Andesite"
(cd "$OUT" && rm -f Andesite-intel-x86_64.zip && ditto -c -k --keepParent Andesite.app Andesite-intel-x86_64.zip)
echo "Built $OUT/Andesite-intel-x86_64.zip"
