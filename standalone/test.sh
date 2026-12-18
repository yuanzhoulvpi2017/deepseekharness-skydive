#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p standalone/build
swiftc -swift-version 5 -module-cache-path "${TMPDIR}/skydive-swift" standalone/ControlAccess.swift native/Style.swift standalone/WebRoute.swift standalone/tests/Routes.swift standalone/Desktop.swift standalone/DeepSeek.swift standalone/Perception.swift standalone/tests/Smoke.swift -o standalone/build/check
if [ "${1:-}" = "--live" ]; then
    say -v Tingting -o standalone/build/probe.aiff "帮我打开计算器"
    afconvert -f WAVE -d LEI16@16000 -c 1 standalone/build/probe.aiff standalone/build/test.wav
fi
standalone/build/check "$@"
if [ "${1:-}" = "--desktop" ] || [ "${1:-}" = "--browser" ] || [ "${1:-}" = "--drag" ]; then
    mkdir -p standalone/build/tests
    sed '/^app.run()$/d' native/main.swift > standalone/build/tests/main.swift
    if [ "$1" = "--drag" ]; then
        cat standalone/tests/Drag.txt >> standalone/build/tests/main.swift
    else
        cat standalone/tests/Panel.txt >> standalone/build/tests/main.swift
    fi
    swiftc -swift-version 5 -D STANDALONE -target arm64-apple-macosx14.0 -module-cache-path "${TMPDIR}/skydive-swift" standalone/build/tests/main.swift native/Dictation.swift native/Style.swift native/Watch.swift native/Guidance.swift native/Ink.swift standalone/*.swift -o standalone/build/panel-test
    if [ "$1" = "--drag" ]; then
        testdir=$(mktemp -d)
        trap 'rm -rf "$testdir"' EXIT
        testapp="$testdir/SkydiveMac.app"
        mkdir -p "$testapp/Contents/MacOS" "$testapp/Contents/Resources"
        cp standalone/Info.plist "$testapp/Contents"
        plutil -replace CFBundleIdentifier -string local.skydive.drag-check "$testapp/Contents/Info.plist"
        cp standalone/build/panel-test "$testapp/Contents/MacOS/Skydive"
        if [ -f standalone/build/Skydive.app/Contents/Resources/Skydive.icns ]; then
            cp standalone/build/Skydive.app/Contents/Resources/Skydive.icns "$testapp/Contents/Resources/"
        fi
        codesign --force --sign - "$testapp"
        "$testapp/Contents/MacOS/Skydive"
    else
        standalone/build/panel-test "$@"
    fi
fi
