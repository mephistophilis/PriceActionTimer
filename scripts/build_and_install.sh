#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT="$REPO_ROOT/PriceActionTimer.xcodeproj"
SCHEME="PriceActionTimer"
DERIVED_DATA="${DERIVED_DATA:-$REPO_ROOT/.build/DerivedData}"
APP_DEST="/Applications/PriceActionTimer.app"
SKIP_INSTALL=0
SKIP_TESTS=0

for arg in "$@"; do
    case "$arg" in
        --no-install) SKIP_INSTALL=1 ;;
        --skip-tests) SKIP_TESTS=1 ;;
        *)
            echo "Usage: $0 [--no-install] [--skip-tests]" >&2
            exit 2
            ;;
    esac
done

if [[ "$SKIP_TESTS" -eq 0 ]]; then
    echo "==> Running unit tests..."
    xcodebuild \
        -project "$PROJECT" \
        -scheme "$SCHEME" \
        -destination 'platform=macOS,arch=arm64' \
        -derivedDataPath "$DERIVED_DATA" \
        test
fi

echo "==> Building Release app..."
xcodebuild \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration Release \
    -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath "$DERIVED_DATA" \
    build

APP_SRC="$DERIVED_DATA/Build/Products/Release/PriceActionTimer.app"
if [[ ! -d "$APP_SRC" ]]; then
    echo "Error: Built app not found at $APP_SRC" >&2
    exit 1
fi

if [[ "$SKIP_INSTALL" -eq 0 ]]; then
    echo "==> Installing to $APP_DEST..."
    pkill -x PriceActionTimer 2>/dev/null || true
    sleep 0.4
    rm -rf "$APP_DEST"
    ditto "$APP_SRC" "$APP_DEST"
    open -a "$APP_DEST"
    echo "==> PriceActionTimer launched."
else
    echo "==> Built app ready at $APP_SRC"
fi
