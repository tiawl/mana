#!/usr/bin/env bash

# Run the conversion matrix against a real LuaJIT binary.
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
LUAJIT="${LUAJIT:-}"

if [[ -z "$LUAJIT" ]]; then
  if [[ -x "$DIR/luajit" ]]; then
    LUAJIT="$DIR/luajit"
  elif command -v luajit >/dev/null 2>&1; then
    LUAJIT="$(command -v luajit)"
  else
    echo "error: no luajit found; set LUAJIT= or place a binary at $DIR/luajit" >&2
    exit 127
  fi
fi

echo "Using LuaJIT: $LUAJIT ($("$LUAJIT" -v 2>&1 | head -1))"
echo "Running conversion_matrix_test.lua $*"
echo
exec "$LUAJIT" "$DIR/conversion_matrix_test.lua" "$@"
