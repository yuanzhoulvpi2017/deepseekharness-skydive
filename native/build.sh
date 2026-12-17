set -eu
app=plugin/Pilot.app
mkdir -p dist "$app/Contents/MacOS"
resources="$app/Contents/Resources"
mkdir -p "$resources"
staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT
icons="$staging/Pilot.iconset"
mkdir -p "$icons"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" plugin/icon.png --out "$icons/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" plugin/icon.png --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$resources/Pilot.icns"
cp native/Info.plist "$app/Contents/"
swiftc -swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path "${TMPDIR}/pilot-swift" -O native/*.swift -o "$app/Contents/MacOS/Pilot"
codesign --force --sign - "$app"
