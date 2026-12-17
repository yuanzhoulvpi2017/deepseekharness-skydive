set -eu
app=plugin/Pilot.app
mkdir -p "$app/Contents/MacOS"
cp native/Info.plist "$app/Contents/"
swiftc -swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path "${TMPDIR}/pilot-swift" -O native/*.swift -o "$app/Contents/MacOS/Pilot"
codesign --force --sign - "$app"
