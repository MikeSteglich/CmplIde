#!/bin/sh
# Builds the library for Excel data (native/) as WebAssembly into web/. Only necessary after a change of the library;
# on GitHub with [build wasm] in the message of a commit. Needs Emscripten (emcmake) in the path.
set -e
cd "$(dirname "$0")/.."
emcmake cmake -S native -B build/wasm -DCMAKE_BUILD_TYPE=Release
cmake --build build/wasm --target xlsdata --parallel
find build/wasm \( -name xlsdata.js -o -name xlsdata.wasm \) -exec cp {} web/ \;
