#!/bin/zsh
# Pairs and swaps two coloured test windows at 51%, 75% and 99% width (about 10 seconds).
# Don't click or type while it runs: the test app has to stay in front.
set -e
cd "${0:A:h}"
out=$(mktemp -d)
app="$out/ScoochTests.app"
mkdir -p "$app/Contents/MacOS"
swiftc -swift-version 5 Sources/{Window,Display,MacTiling,Slide,Stage}.swift Tests/main.swift -o "$app/Contents/MacOS/ScoochTests"
sed -e 's/local.duet.windowpair/local.duet.tests/; s/>Scooch</>ScoochTests</' -e '/LSUIElement/d' Info.plist > "$app/Contents/Info.plist"
codesign --force --sign - "$app" 2>/dev/null
open -n -W --stdout "$out/log" --stderr "$out/log" "$app"
grep -v "Scooch: slide" "$out/log"
tail -1 "$out/log" | grep -q "ALL PASSED"
