#!/bin/zsh
# Builds Scooch.app next to this script.
set -e
cd "${0:A:h}"
app=Scooch.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
# Makes the Liquid Glass icon, and a regular one for versions of macOS before 26.
xcrun actool Icon/Scooch.icon --compile "$app/Contents/Resources" --app-icon Scooch --platform macosx \
  --minimum-deployment-target 14.0 --output-partial-info-plist /dev/null --errors --warnings > /dev/null
cp Info.plist "$app/Contents/Info.plist"
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macosx14.0" Sources/*.swift -o "$app/Contents/MacOS/Scooch"

# A real certificate keeps the Accessibility permission valid across rebuilds.
# With ad-hoc signing ("-") macOS asks for it again after every build.
identity=$(security find-identity -v -p codesigning | awk '/Apple Development|Developer ID Application/ {print $2; exit}')
# Hardened runtime stops other programs from loading code into Scooch and borrowing its permission.
codesign --force --options runtime --sign "${identity:--}" "$app"
echo "Built $PWD/$app"
