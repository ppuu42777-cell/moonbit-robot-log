#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

moon build --target wasm-gc --release cmd/wasm
RAW_WASM="_build/wasm-gc/release/build/cmd/wasm/wasm.wasm"
mkdir -p web
cp "$RAW_WASM" web/ros2_log_timeline.wasm
ls -lh web/ros2_log_timeline.wasm
