#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
GO_DIR="$ROOT_DIR/go"
SWIFT_DIR="$ROOT_DIR/swift-ui"
RES_DIR="$SWIFT_DIR/Sources/ai_proxy/Resources"
GO_BIN_NAME="ai-proxy-server"

echo "[1/2] Build Go binary (debug)"
mkdir -p "$RES_DIR"
pushd "$GO_DIR" >/dev/null
GO111MODULE=on CGO_ENABLED=0 go build -o "$RES_DIR/$GO_BIN_NAME" .
popd >/dev/null
chmod +x "$RES_DIR/$GO_BIN_NAME"

echo "[2/2] Run Swift UI"
cd "$SWIFT_DIR"
swift run

