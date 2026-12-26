#!/bin/sh
# File-based negative compile-reject runner for Sersir (S15, A40).
# Separates Sersir schema diagnostics (tests/reject/schema/) from Nimony
# compiler errors (tests/reject/nimony/) and enforces exact reason matching.
set -eu

root=$(cd "$(dirname "$0")/../.." && pwd)
compiler=${NIMONY:-nimony}
self_test_only=false
skip_self_test=false
external_cache=""

while [ $# -gt 0 ]; do
  case "$1" in
    --self-test)
      self_test_only=true
      shift
      ;;
    --no-self-test)
      skip_self_test=true
      shift
      ;;
    --nimcache)
      shift
      [ $# -gt 0 ] || { echo "missing argument for --nimcache" >&2; exit 2; }
      external_cache=$1
      shift
      ;;
    --help|-h)
      echo "usage: $0 [--self-test] [--no-self-test] [--nimcache DIR] [file ...]" >&2
      exit 0
      ;;
    -*)
      echo "unknown option: $1" >&2
      exit 2
      ;;
    *)
      break
      ;;
  esac
done

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cache=${external_cache:-"$tmp/cache"}
mkdir -p "$cache"

parse_header() {
  file=$1
  h_id=""
  h_mode=""
  h_cat=""
  h_expect=""
  line_no=0
  while IFS= read -r line; do
    line_no=$((line_no + 1))
    case "$line_no" in
      1)
        case "$line" in
          '# id: '*) h_id=${line#'# id: '} ;;
          *) echo "FAIL [$file]: line 1 must be '# id: <caseId>'" >&2; return 1 ;;
        esac
        ;;
      2)
        case "$line" in
          '# mode: '*) h_mode=${line#'# mode: '} ;;
          *) echo "FAIL [$file]: line 2 must be '# mode: <check|c|n>'" >&2; return 1 ;;
        esac
        ;;
      3)
        case "$line" in
          '# category: '*) h_cat=${line#'# category: '} ;;
          *) echo "FAIL [$file]: line 3 must be '# category: <schema|nimony>'" >&2; return 1 ;;
        esac
        ;;
      4)
        case "$line" in
          '# expect: '*) h_expect=${line#'# expect: '} ;;
          *) echo "FAIL [$file]: line 4 must be '# expect: <diagnostic substring>'" >&2; return 1 ;;
        esac
        break
        ;;
    esac
  done < "$file"

  if [ -z "$h_id" ] || [ -z "$h_mode" ] || [ -z "$h_cat" ] || [ -z "$h_expect" ]; then
    echo "FAIL [$file]: incomplete reject metadata header" >&2
    return 1
  fi
  stem=$(basename "$file" .nim)
  if [ "$h_id" != "$stem" ]; then
    echo "FAIL [$file]: id '$h_id' does not match filename stem '$stem'" >&2
    return 1
  fi
  case "$h_mode" in
    check|c|n) ;;
    *) echo "FAIL [$file]: unsupported mode '$h_mode' (expected check, c, or n)" >&2; return 1 ;;
  esac
  case "$h_cat" in
    schema|nimony) ;;
    *) echo "FAIL [$file]: unsupported category '$h_cat' (expected schema or nimony)" >&2; return 1 ;;
  esac
  return 0
}

run_case() {
  file=$1
  enforce_dir=${2:-true}
  parse_header "$file" || return 1

  if [ "$enforce_dir" = true ]; then
    dir_cat=$(basename "$(dirname "$file")")
    if [ "$dir_cat" != "$h_cat" ]; then
      echo "FAIL [$h_id]: category '$h_cat' does not match directory '$dir_cat'" >&2
      return 1
    fi
  fi

  log="$tmp/case.log"
  if "$compiler" --silentMake --path:"$root/src" --path:"$root/tests" \
      --nimcache:"$cache" "$h_mode" "$file" > "$log" 2>&1; then
    echo "FAIL [$h_id]: unexpected compile success (expected $h_cat diagnostic: $h_expect)" >&2
    cat "$log" >&2
    return 1
  fi

  case "$h_cat" in
    schema)
      if ! grep -Fq "Error: sersir:" "$log"; then
        echo "FAIL [$h_id]: expected sersir schema diagnostic, got non-schema compiler error" >&2
        cat "$log" >&2
        return 1
      fi
      ;;
    nimony)
      if ! grep -F "Error:" "$log" | grep -Fvq "Error: sersir:"; then
        echo "FAIL [$h_id]: expected nimony compiler error, got sersir schema diagnostic" >&2
        cat "$log" >&2
        return 1
      fi
      ;;
  esac

  if ! grep -Fq -- "$h_expect" "$log"; then
    echo "FAIL [$h_id]: diagnostic mismatch (expected: $h_expect)" >&2
    cat "$log" >&2
    return 1
  fi

  if [ "$h_cat" = schema ] && ! grep -F -- "$h_expect" "$log" | grep -Fq "Error: sersir:"; then
    echo "FAIL [$h_id]: expected sersir schema diagnostic, matched only non-schema error" >&2
    cat "$log" >&2
    return 1
  fi
  if [ "$h_cat" = nimony ] && ! grep -F -- "$h_expect" "$log" | grep -Fvq "Error: sersir:"; then
    echo "FAIL [$h_id]: expected nimony compiler error, matched only sersir schema diagnostic" >&2
    cat "$log" >&2
    return 1
  fi

  echo "rejected [$h_cat/$h_mode] $h_id"
}

assert_runner_fails() {
  meta_name=$1
  meta_file=$2
  want_reason=$3
  meta_log="$tmp/meta.log"
  if run_case "$meta_file" false > "$meta_log" 2>&1; then
    echo "A40 SELF-TEST FAILED [$meta_name]: runner unexpectedly passed" >&2
    cat "$meta_log" >&2
    exit 1
  fi
  if ! grep -Fq -- "$want_reason" "$meta_log"; then
    echo "A40 SELF-TEST FAILED [$meta_name]: expected failure reason '$want_reason'" >&2
    cat "$meta_log" >&2
    exit 1
  fi
  echo "self-test [$meta_name] caught: $want_reason"
}

run_self_tests() {
  st="$tmp/selftest"
  mkdir -p "$st"

  # Positive control: real Sersir schema diagnostic matches exact expectation.
  cat > "$st/a40ControlSchema.nim" <<'NIM'
# id: a40ControlSchema
# mode: check
# category: schema
# expect: sersir: skipSerializeIf is not allowed in paired schema Row.n
import sersir, named
func isZero(x: int): bool = x == 0
type Row {.serde.} = object
  n {.skipSerializeIf(isZero).}: int
var w: KeyWriter
discard encode(w, Row(n: 0))
NIM
  run_case "$st/a40ControlSchema.nim" false >/dev/null

  # A40a: Compilation fails non-zero with real Sersir error, but expected diagnostic is wrong.
  cat > "$st/a40WrongSchemaDiag.nim" <<'NIM'
# id: a40WrongSchemaDiag
# mode: check
# category: schema
# expect: sersir: intentionally wrong diagnostic
import sersir, named
func isZero(x: int): bool = x == 0
type Row {.serde.} = object
  n {.skipSerializeIf(isZero).}: int
var w: KeyWriter
discard encode(w, Row(n: 0))
NIM
  assert_runner_fails a40WrongSchemaDiag "$st/a40WrongSchemaDiag.nim" "diagnostic mismatch"

  # A40b: Parser error when expecting a Sersir schema diagnostic MUST fail even if substring matches.
  cat > "$st/a40ParserInsteadOfSchema.nim" <<'NIM'
# id: a40ParserInsteadOfSchema
# mode: check
# category: schema
# expect: Error:
type Broken = object
  x: (
NIM
  assert_runner_fails a40ParserInsteadOfSchema "$st/a40ParserInsteadOfSchema.nim" "expected sersir schema diagnostic"

  # A40c: Compilation fails non-zero with Nimony error, but expected diagnostic is wrong.
  cat > "$st/a40WrongNimonyDiag.nim" <<'NIM'
# id: a40WrongNimonyDiag
# mode: check
# category: nimony
# expect: intentionally wrong nimony diagnostic
discard noSuchIdentifierAnywhere
NIM
  assert_runner_fails a40WrongNimonyDiag "$st/a40WrongNimonyDiag.nim" "diagnostic mismatch"

  # A40d: Valid file that compiles cleanly MUST fail the reject runner.
  cat > "$st/a40UnexpectedSuccess.nim" <<'NIM'
# id: a40UnexpectedSuccess
# mode: check
# category: nimony
# expect: Error:
let ok = 1
discard ok
NIM
  assert_runner_fails a40UnexpectedSuccess "$st/a40UnexpectedSuccess.nim" "unexpected compile success"

  # A40e: Sersir schema diagnostic misclassified under nimony category MUST fail.
  cat > "$st/a40SchemaInNimonyCategory.nim" <<'NIM'
# id: a40SchemaInNimonyCategory
# mode: check
# category: nimony
# expect: sersir:
import sersir, named
func isZero(x: int): bool = x == 0
type Row {.serde.} = object
  n {.skipSerializeIf(isZero).}: int
var w: KeyWriter
discard encode(w, Row(n: 0))
NIM
  assert_runner_fails a40SchemaInNimonyCategory "$st/a40SchemaInNimonyCategory.nim" "expected nimony compiler error"

  # Positive control: mode c also enforces exact schema diagnostic.
  cat > "$st/a40ControlModeC.nim" <<'NIM'
# id: a40ControlModeC
# mode: c
# category: schema
# expect: sersir: skipSerializeIf is not allowed in paired schema Row.n
import sersir, named
func isZero(x: int): bool = x == 0
type Row {.serde.} = object
  n {.skipSerializeIf(isZero).}: int
var w: KeyWriter
discard encode(w, Row(n: 0))
NIM
  run_case "$st/a40ControlModeC.nim" false >/dev/null

  # A40f: Unsupported compiler mode in metadata header MUST fail.
  cat > "$st/a40InvalidMode.nim" <<'NIM'
# id: a40InvalidMode
# mode: bogus
# category: nimony
# expect: Error:
discard noSuchIdentifierAnywhere
NIM
  assert_runner_fails a40InvalidMode "$st/a40InvalidMode.nim" "unsupported mode"

  echo "A40 reject runner self-tests passed"
}

if [ "$self_test_only" = true ]; then
  run_self_tests
  exit 0
fi

if [ "$skip_self_test" = false ]; then
  run_self_tests
fi

if [ $# -gt 0 ]; then
  for f in "$@"; do
    run_case "$f" false
  done
  exit 0
fi

# Verify no stray .nim files exist outside schema/ and nimony/
strays=$(find "$root/tests/reject" -maxdepth 1 -type f -name '*.nim' -print)
if [ -n "$strays" ]; then
  echo "FAIL: stray reject files outside schema/ or nimony/: $strays" >&2
  exit 1
fi

seen_ids="$tmp/seen_ids"
: > "$seen_ids"
schema_count=0
nimony_count=0

for cat in nimony schema; do
  for f in "$root/tests/reject/$cat"/*.nim; do
    [ -f "$f" ] || continue
    stem=$(basename "$f" .nim)
    if grep -Fxq -- "$stem" "$seen_ids"; then
      echo "FAIL: duplicate reject case id '$stem'" >&2
      exit 1
    fi
    printf '%s\n' "$stem" >> "$seen_ids"
    run_case "$f" true
    if [ "$cat" = schema ]; then
      schema_count=$((schema_count + 1))
    else
      nimony_count=$((nimony_count + 1))
    fi
  done
done

total=$((schema_count + nimony_count))
if [ "$total" -eq 0 ]; then
  echo "FAIL: no reject cases found under tests/reject/" >&2
  exit 1
fi
echo "All $total reject cases passed ($schema_count schema, $nimony_count nimony)"
