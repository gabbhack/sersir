#!/bin/bash
# Shared entry point; use the checked-out core, not a package installed globally.
set -euo pipefail
export SERSIR=$(cd "$(dirname "$0")/.." && pwd)
case ${1:-} in
  test)
    cd "${2:-$SERSIR}"
    "$SERSIR/tools/format.sh" --check "$PWD"
    # Each suite runs check, C and native in debug/release, then negative cases.
    tests/check.sh
    "$SERSIR/tools/examples.sh"
    ;;
  integration)
    json=$(cd "${2:?JSON checkout}" && pwd)
    msgpack=$(cd "${3:?MessagePack checkout}" && pwd)
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    for test in "$SERSIR"/tests/integration/*.nim; do
      for mode in check c 'c -d:release' n 'n -d:release'; do
        "${NIMONY:-nimony}" --silentMake $mode -r --nimcache:"$tmp/cache" --path:"$SERSIR/src" \
          --path:"$SERSIR/tests" --path:"$json/src" --path:"$msgpack/src" "$test"
      done
    done
    (cd "$SERSIR" && tools/examples.sh --json "$json")
    "$0" test "$json"
    "$0" test "$msgpack"
    ;;
  bench) (cd "${2:-$SERSIR}" && bench/run.sh) ;;
  *) echo "usage: $0 {test [package]|bench [package]|integration JSON MSGPACK}" >&2; exit 2 ;;
esac
