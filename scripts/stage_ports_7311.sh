#!/bin/bash
# Export the pinned public driver sources and reconstruct the 7.3.11 patch bases.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
export LC_ALL=C.UTF-8
exec python3 -IB "$ROOT/scripts/port_stage/stage.py" "${OP13_PORT_DIR:-$ROOT/out/ports-7311}" "$@"
