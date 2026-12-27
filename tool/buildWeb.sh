#!/bin/sh
# Builds the web version of Cmpl Studio into build/web. It belongs into the root of a CMPL server, which answers under
# /v1/ of the same address (see CmplServer, deploy/setupServer.sh). Needs only Flutter.
set -e
cd "$(dirname "$0")/.."
flutter clean
flutter pub get
# CanvasKit from the own server, not from www.gstatic.com (privacy)
flutter build web --release --no-web-resources-cdn
