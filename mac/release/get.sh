#!/bin/bash
# get.sh <name> <sha256> <folder> : one of our own files, from our own page, and only if it is the file that was meant.
set -euo pipefail
[[ $1 =~ ^[A-Za-z0-9._/-]+$ && $1 != *..* && $2 =~ ^[0-9a-f]{64}$ ]] || { echo "bad name or sum"; exit 1; }
mkdir -p "$3"
to="$3/$(basename "$1")"
curl -fsSL --proto '=https' --retry 3 -o "$to" "https://claudi.botomat.co.il/mac/$1"
echo "$2  $to" | shasum -a 256 -c
