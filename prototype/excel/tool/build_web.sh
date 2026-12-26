#!/bin/sh
# Builds the C++ library as WebAssembly and then the web app.
# Needs Emscripten (emcmake) in PATH.
set -e
cd "$(dirname "$0")/.."
emcmake cmake -S native -B build/wasm -DCMAKE_BUILD_TYPE=Release
cmake --build build/wasm --target xlsdata --parallel
cp build/wasm/xlsdata.js build/wasm/xlsdata.wasm web/
flutter build web
