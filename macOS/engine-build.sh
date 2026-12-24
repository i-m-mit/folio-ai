#!/bin/zsh
# Bundle only the modules used by engine.mjs, not the server, user data or models.
set -euo pipefail
cd "${0:A:h}"
contents=$1
helpers="$contents/Helpers"
engine="$contents/Resources/Engine"
deps="$engine/node_modules"
mkdir -p "$helpers" "$deps" "$engine/dist"
node_bin=$(node -p 'process.execPath')
arch=$(node -p 'process.arch')
cp "$node_bin" "$helpers/node"
if [[ -f "${node_bin:h:h}/LICENSE" ]]; then
    cp "${node_bin:h:h}/LICENSE" "$engine/Node-LICENSE"
else
    echo 'Use a standalone Node installation with the Node license in its root.' >&2
    exit 1
fi
cp engine.mjs "$engine/"
cd ../podcast-studio
for helper in teacher dialogue; do
    env -u SDKROOT swiftc -target "$(uname -m)-apple-macos26.0" -parse-as-library "$helper.swift" -o "$helpers/$helper"
done
cp books.js lessons.js podcast.js neural.js voice-files.json package.json "$engine/"
cp dist/{plan,progress,quiz}.js "$engine/dist/"
cp -R dist/voices "$contents/Resources/"
cd ../macOS/.build/dependencies
for dep in htmlparser2 domhandler domutils dom-serializer domelementtype entities yauzl pend phonemizer onnxruntime-common; do
    cp -R "node_modules/$dep" "$deps/$dep"
done
ort="onnxruntime-node/bin/napi-v6/darwin/$arch"
mkdir -p "$deps/$ort"
cp -R node_modules/onnxruntime-node/{package.json,dist} "$deps/onnxruntime-node/"
cp "node_modules/$ort/"{libonnxruntime.1.dylib,onnxruntime_binding.node} "$deps/$ort/"
