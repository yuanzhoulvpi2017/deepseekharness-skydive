set -eu
app=plugin/dsh-skydive.app
mkdir -p dist "$app/Contents/MacOS"
resources="$app/Contents/Resources"
mkdir -p "$resources"
staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT
icons="$staging/dsh-skydive.iconset"
mkdir -p "$icons"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" native/dsh-skydive.png --out "$icons/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" native/dsh-skydive.png --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
# DSH accepts at most 256 KiB for a plugin's metadata icon.
icon="$icons/icon_256x256.png"
if [ "$(wc -c < "$icon")" -gt 262144 ]; then
    echo "dsh-skydive plugin icon exceeds 256 KiB" >&2
    exit 1
fi
cp "$icon" plugin/icon.png
iconutil -c icns "$icons" -o "$resources/dsh-skydive.icns"
cp native/Info.plist "$app/Contents/"
swiftc -swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path "${TMPDIR}/skydive-swift" -O native/*.swift -o "$app/Contents/MacOS/dsh-skydive"
codesign --force --sign - "$app"
