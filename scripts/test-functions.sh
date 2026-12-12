#!/usr/bin/env bash
# ruff + mypy + pytest for functions/ (uses functions/venv).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../functions"
source venv/bin/activate
ruff check . && mypy . && pytest "$@"
