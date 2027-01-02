#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
echo "Instrumented timings (--mm:./bench/counted.nim with allocation counters)" >&2
for backend in c n; do
  echo "backend=$backend"
  "${NIMONY:-nimony}" --silentMake "$backend" -d:release -d:nimTypeNames \
    --mm:./bench/counted.nim --path:src --path:tests --nimcache:"$work/$backend" -r bench/codecs.nim
done
