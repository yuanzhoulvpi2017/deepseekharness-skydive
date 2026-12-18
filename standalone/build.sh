#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
out=standalone/build
app=$out/Skydive.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp standalone/Info.plist "$app/Contents/"
icons=$(mktemp -d)/Skydive.iconset
mkdir "$icons"
for n in 16 32 128 256 512; do
    sips -z "$n" "$n" native/dsh-skydive.png --out "$icons/icon_${n}x${n}.png" >/dev/null
    sips -z "$((2*n))" "$((2*n))" native/dsh-skydive.png --out "$icons/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/Skydive.icns"
rm -rf "$(dirname "$icons")"
swiftc -swift-version 5 -D STANDALONE -target arm64-apple-macosx14.0 -module-cache-path "${TMPDIR}/skydive-swift" -O native/main.swift native/Dictation.swift native/Style.swift native/Watch.swift native/Guidance.swift native/Ink.swift standalone/*.swift -o "$app/Contents/MacOS/Skydive"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
ditto -c -k --keepParent "$app" "$out/Skydive-Mac.zip"
