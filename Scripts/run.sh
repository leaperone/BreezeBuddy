#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT_DIR/Scripts/build-app.sh"
open "$ROOT_DIR/dist/小风扇.app"
