#!/usr/bin/env bash
# Builds the test harness's web benchmark with CanvasKit (build/web-canvaskit)
# and skwasm (build/web-skwasm). The browser modules must be present:
# scripts/fetch_web_ffi.sh at the repository root.
set -euo pipefail
cd "$(dirname "$0")/../.."
flutter build web --release --dart-define=WEB_BENCHMARK=true --output build/web-canvaskit
flutter build web --release --wasm --dart-define=WEB_BENCHMARK=true --output build/web-skwasm
