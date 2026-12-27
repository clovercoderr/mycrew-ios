#!/bin/bash
# tools/changelog.sh v0.1-build3      prints that part of CHANGELOG.md, and fails when there is none.
set -euo pipefail
cd "$(dirname "$0")/.."
[ $# = 1 ] || { sed -n 2p "$0"; exit 2; }
awk -v tag="$1" '/^## /{on = ($2 == tag); next} on' CHANGELOG.md | awk 'NF{seen = 1; print} !NF && seen{print}' | grep . ||
  { echo "CHANGELOG.md has nothing under \"## $1\"." >&2; exit 1; }
