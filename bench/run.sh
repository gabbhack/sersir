#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
for backend in c n; do
  echo "backend=$backend"
  "${NIMONY:-nimony}" --silentMake "$backend" -d:release -d:nimTypeNames --mm:./bench/counted.nim --path:src --path:tests -r bench/codecs.nim
done
