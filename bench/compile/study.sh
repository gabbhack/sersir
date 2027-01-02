#!/bin/sh
# Build outside the checkout; keep study setup and timed compiles isolated.
set -eu
export LC_ALL=C
STUDY_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
STUDY_TMP=$(mktemp -d "${TMPDIR:-/tmp}/sersir-study.XXXXXXXX")
STUDY_TMP=$(cd "$STUDY_TMP" && pwd)
export STUDY_DIR STUDY_TMP
trap 'rm -rf -- "$STUDY_TMP"' EXIT
"${NIMONY:-nimony}" --silentMake c --nimcache:"$STUDY_TMP/driver" -o:"$STUDY_TMP/study" "$STUDY_DIR/study.nim"
if [ "${1:-}" = runtime ]; then
  echo "Instrumented timings (--mm:./bench/counted.nim with allocation counters)" >&2
fi
"$STUDY_TMP/study" "$@"
