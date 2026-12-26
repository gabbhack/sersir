#!/bin/sh
# Run from any directory. Point NIMONY at a specific compiler if needed.
set -eu
cd "$(dirname "$0")/.."
case "${1:-}" in
  --check-only) semantic=true ;;
  '') semantic=false ;;
  *) echo "usage: $0 [--check-only]" >&2; exit 2 ;;
esac
compiler=${NIMONY:-nimony}
# Exercise the offline evidence validators on synthetic inputs only.
if ! "$semantic"; then bench/compile/study.sh test; fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
run() { "$compiler" --silentMake --path:"$PWD/src" --path:"$PWD/tests" --nimcache:"$tmp/cache" "$@"; }
for test in tests/t*.nim tests/compiler/tnimony.nim; do
  echo "$test"
  run check "$test"
  if "$semantic"; then continue; fi
  for backend in c n; do
    run "$backend" -r "$test"
    run "$backend" -d:release -r "$test"
  done
done

# Verify the verifier even when ordinary assertions are off. Do not treat
# compiler failures, loader errors or unrelated test failures as a pass.
catchFault() {
  if run c -r -d:noAssertions "-d:$1" tests/faults.nim > "$tmp/log" 2>&1 ||
      ! grep -Fq "[Assertion Failure] sersir/$2" "$tmp/log"; then
    echo "Expected conformance failure: $1" >&2
    cat "$tmp/log" >&2
    exit 1
  fi
  echo "caught $1"
}
if "$semantic"; then
  run check tests/faults.nim
else
  catchFault sersirWrongCount 'reader/sample: invalidValue'
  catchFault ignoreTail 'reader/trailing: expected trailingData, got success'
  catchFault dropPath "reader/overflow: expected path '/0/1', got ''"
fi

# Verify exact .s.nif constructor parity against cost.nim/SchemaPlan (R4 / S12).
tests/check_ctors.sh

# Run file-based negative compile-reject suite (S15, A40).
tests/reject/run.sh --nimcache "$tmp/cache"
