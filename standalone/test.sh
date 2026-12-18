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
if [ "${1:-}" = "--desktop" ] || [ "${1:-}" = "--browser" ]; then
    mkdir -p standalone/build/tests
    sed '/^app.run()$/d' native/main.swift > standalone/build/tests/main.swift
    cat standalone/tests/Panel.txt >> standalone/build/tests/main.swift
    swiftc -swift-version 5 -D STANDALONE -target arm64-apple-macosx14.0 -module-cache-path "${TMPDIR}/skydive-swift" standalone/build/tests/main.swift native/Dictation.swift native/Style.swift native/Watch.swift native/Guidance.swift native/Ink.swift standalone/*.swift -o standalone/build/panel-test
    standalone/build/panel-test "$@"
fi
