#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
GO_DIR="$ROOT_DIR/go"
SWIFT_DIR="$ROOT_DIR/swift-ui"
RES_DIR="$SWIFT_DIR/Sources/ai_proxy/Resources"
GO_BIN_NAME="ai-proxy-server"

MODE="${1:-debug}" # debug | release

if [[ "$MODE" != "debug" && "$MODE" != "release" ]]; then
  echo "Usage: $0 [debug|release]"
  exit 1
fi

echo "[1/3] Build Go binary ($MODE)"
mkdir -p "$RES_DIR"

pushd "$GO_DIR" >/dev/null
if [[ "$MODE" == "release" ]]; then
  GO111MODULE=on CGO_ENABLED=0 go build -ldflags="-s -w" -o "$RES_DIR/$GO_BIN_NAME" .
else
  GO111MODULE=on CGO_ENABLED=0 go build -o "$RES_DIR/$GO_BIN_NAME" .
fi
popd >/dev/null

chmod +x "$RES_DIR/$GO_BIN_NAME"

echo "[2/3] Build Swift UI ($MODE)"
pushd "$SWIFT_DIR" >/dev/null
if [[ "$MODE" == "release" ]]; then
  swift build -c release
else
  swift build
fi
popd >/dev/null

echo "[3/3] Done"
echo "Go binary: $RES_DIR/$GO_BIN_NAME"
if [[ "$MODE" == "release" ]]; then
  echo "Swift binary: $SWIFT_DIR/.build/arm64-apple-macosx/release/ai_proxy"
else
  echo "Swift binary: $SWIFT_DIR/.build/arm64-apple-macosx/debug/ai_proxy"
fi

