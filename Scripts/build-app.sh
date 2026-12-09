#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

CONFIG="release"
INSTALL=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --debug)
      CONFIG="debug"
      shift
      ;;
    --install)
      INSTALL=true
      shift
      ;;
    *)
      echo "Unknown flag: $1" >&2
      echo "Usage: $0 [--debug] [--install]" >&2
      exit 1
      ;;
  esac
done

echo "Building Bregda ($CONFIG)..."
swift build -c "$CONFIG" --product Bregda

BIN_PATH="$(swift build -c "$CONFIG" --show-bin-path)"
EXEC_SRC="${BIN_PATH}/Bregda"
if [[ ! -f "$EXEC_SRC" ]]; then
  echo "Executable not found: $EXEC_SRC" >&2
  exit 1
fi

APP_DIR="${ROOT_DIR}/dist/Bregda.app"
if [[ -d "$APP_DIR" ]]; then
  rm -rf "$APP_DIR"
fi

mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"

cp "$EXEC_SRC" "${APP_DIR}/Contents/MacOS/Bregda"
chmod +x "${APP_DIR}/Contents/MacOS/Bregda"
cp "${ROOT_DIR}/Resources/Info.plist" "${APP_DIR}/Contents/Info.plist"

echo "Generating AppIcon.icns..."
swift "${ROOT_DIR}/Scripts/generate-icon.swift" \
  "${APP_DIR}/Contents/Resources/AppIcon.icns"

echo "Linting Info.plist..."
plutil -lint "${APP_DIR}/Contents/Info.plist"

echo "Codesigning..."
codesign --force --deep --sign - --identifier io.github.sheathedsharp.bregda "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [[ -x "$LSREGISTER" ]]; then
  "$LSREGISTER" -f "$APP_DIR" || true
fi

if [[ "$INSTALL" == true ]]; then
  echo "Installing to /Applications/Bregda.app..."
  rm -rf "/Applications/Bregda.app"
  ditto "$APP_DIR" "/Applications/Bregda.app"
  if [[ -x "$LSREGISTER" ]]; then
    "$LSREGISTER" -f /Applications/Bregda.app || true
  fi
  echo "Installed: /Applications/Bregda.app"
fi

echo ""
echo "Built: ${APP_DIR}"
echo "Next: open \"${APP_DIR}\" or run with --install to copy to /Applications."
