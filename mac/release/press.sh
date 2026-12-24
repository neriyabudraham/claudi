#!/bin/bash
# press.sh <process> <button> [seconds] : finds the button in the windows of a program and presses it, like a hand would (press.swift).
set -euo pipefail
tool=${TMPDIR:-/tmp}/claudi-press
[ -x "$tool" ] || swiftc -O "$(cd "$(dirname "$0")" && pwd)/press.swift" -o "$tool"
exec "$tool" "$@"
