#!/bin/sh
# Builds Rain.saver and runs it in a window, without installing it.
#   tools/preview.sh            build and open the preview
# Keys in the window: 1 street, 2 summer trees, 3 autumn trees, 4 river, 5 Tokyo, 6 skyscrapers, 7 landing, 8 airport, R new scene, H heavy rain, O options, F full screen;
# for the trees, A daylight, W window light, L lamps, T number of trees.
set -e
root="$(cd "$(dirname "$0")/.." && pwd)"
out="${TMPDIR:-/tmp}/rain-preview"
mkdir -p "$out"

echo "Building Rain.saver…"
xcodebuild -project "$root/rain.xcodeproj" -scheme rain -configuration Release \
    -derivedDataPath "$out/build" build 2>&1 | grep -E "error|warning: |BUILD" || true
saver="$out/build/Build/Products/Release/Rain.saver"
[ -d "$saver" ] || { echo "Build failed: no Rain.saver"; exit 1; }

if [ ! -x "$out/Preview" ] || [ "$root/tools/Preview.swift" -nt "$out/Preview" ]; then
    echo "Building the preview window…"
    xcrun swiftc -O -o "$out/Preview" "$root/tools/Preview.swift" -framework AppKit -framework ScreenSaver
fi
exec "$out/Preview" "$saver"
