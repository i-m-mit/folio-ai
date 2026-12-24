#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
mkdir -p .build
# The standalone 27.x command line tools may lack the SwiftUI @State macro.
# Prefer a co-installed 26.x SDK unless the developer selected one explicitly.
if [[ -z ${SDKROOT:-} ]]; then
    sdk="$(xcrun --show-sdk-path)"
    if [[ -d "${sdk:h}/MacOSX26.sdk" ]]; then
        export SDKROOT="${sdk:h}/MacOSX26.sdk"
    fi
fi
flags=(-swift-version 6 -target "$(uname -m)-apple-macos14.0" -parse-as-library)
if [[ ${1:-} == test ]]; then
    swiftc "${flags[@]}" Sources/FolioCore/*.swift Sources/Folio/{Studio,Narrator}.swift Tests/FolioCoreTests/*.swift -o .build/FolioTests
    .build/FolioTests "${@:2}"
    exit
fi

stage=$(mktemp -d .build/stage.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
app="$stage/Folio.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
swiftc "${flags[@]}" -O Sources/*/*.swift -o "$app/MacOS/Folio"
cp Info.plist "$app/"
cp ../podcast-studio/dist/hero.png "$app/Resources/"
swift Icon.swift "$stage/Folio.iconset"
iconutil -c icns "$stage/Folio.iconset" -o "$app/Resources/Folio.icns"
codesign --force --sign - "$stage/Folio.app"
codesign --verify --strict "$stage/Folio.app"
ditto "$stage/Folio.app" .build/Folio.app
if [[ ${1:-} == dmg ]]; then
    mkdir "$stage/installer"
    mv "$stage/Folio.app" "$stage/installer/"
    ln -s /Applications "$stage/installer/Applications"
    hdiutil create -ov -volname Folio -srcfolder "$stage/installer" -format UDZO .build/Folio.dmg
    hdiutil verify .build/Folio.dmg
fi
