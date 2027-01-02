#!/bin/bash
# Ownership failures are reported after semantic checking. Use both codegens.
set -euo pipefail
# Resolve sibling paths from the caller before entering the fixture directory.
json=$(realpath "$1")
msgpack=$(realpath "$2")
postcard=$(realpath "$3")
cd "$(dirname "$0")"
compiler=${NIMONY:-nimony}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
paths=(--path:"$PWD/../../src" --path:"$json/src" --path:"$msgpack/src" --path:"$postcard/src")
build() { "$compiler" --silentMake "--nimcache:$tmp/cache" "${paths[@]}" "$backend" "$@"; }
reject() {
  local pattern=$1; shift
  if build "$@" >"$tmp/log" 2>&1 || ! grep -Fq "$pattern" "$tmp/log"; then
    echo "Expected $pattern from $*" >&2
    cat "$tmp/log" >&2
    exit 1
  fi
  echo "$backend: rejected $* ($pattern)"
}
# Deliberately break the checked scalar scanner in disposable copies.
scan="$json/src/sersir_json/scan.nim"
sed 's/let c = text\[i\]/let c = text[i + 1]/' "$scan" >"$tmp/badindex.nim"
if cmp -s "$scan" "$tmp/badindex.nim"; then
  echo "Failed to mutate the scanner index in $scan" >&2
  exit 1
fi
sed 's/result = text\.len$/result = text.len + 1/' "$scan" >"$tmp/badreturn.nim"
if cmp -s "$scan" "$tmp/badreturn.nim"; then
  echo "Failed to mutate the scanner return value in $scan" >&2
  exit 1
fi
for backend in c n; do
  build -r borrow.nim
  reject 'escapes the proc' -d:leak borrow.nim
  reject 'is borrowed and cannot be mutated' -d:mutate borrow.nim
  for cursor in jsonCursor msgCursor postCursor; do
    build -r "-d:$cursor" cursor.nim
    reject 'escapes the proc' "-d:$cursor" -d:leak cursor.nim
    reject 'is borrowed and cannot be mutated' "-d:$cursor" -d:mutate cursor.nim
  done
  build -r indices.nim
  reject 'expected: FieldId but got: RecordId' -d:fail indices.nim
  reject "got: RecordPosition but wanted: SpellingId" -d:badSpelling indices.nim
  reject "got: ElementPosition but wanted: PairPosition" -d:badPair indices.nim
  reject "got: SpellingId but wanted: RecordPosition" -d:badField indices.nim
  reject 'not the last usage' ensure.nim
  reject "'=dup' is not available" badSlot.nim
  # Every cursor or writer is a single owner, both on return and assignment.
  for pair in 'sersir_json/writer JsonWriter[string]' 'sersir_msgpack/reader MsgReader' \
      'sersir_msgpack/writer MsgWriter' 'sersir_postcard/reader PostcardReader' \
      'sersir_postcard/writer PostcardWriter'; do
    read -r module ty <<<"$pair"
    file="$tmp/guard${ty%%[*}.nim"
    cat > "$file" <<NIM
import $module
var a, b: $ty
when defined(assign):
  proc duplicate(d: var $ty; x: $ty) = d = x
  duplicate(b, a)
else:
  proc duplicate(x: $ty): $ty = x
  b = duplicate(a)
NIM
    reject "'=dup' is not available" "$file"
    reject "'=dup' is not available" -d:assign "$file"
  done
  reject 'cannot prove contract' "$tmp/badindex.nim"
  reject 'postcondition violated' "$tmp/badreturn.nim"
  for mode in debug release; do
    flags=(); if [[ $mode == release ]]; then flags=(-d:release); fi
    build -r "${flags[@]}" copynums.nim >"$tmp/counts"
    build -r "${flags[@]}" tablekey.nim >>"$tmp/counts"
    cat "$tmp/counts"
    awk '
      NF!=4 || $3!="copies=0" {exit 1}
      {limit=0}
      $1=="opt" && $2=="read" {limit=1}
      $4 !~ /^dups=[0-9]+$/ || substr($4,6)+0>limit {exit 1}
      END {if(NR!=19) exit 1}' "$tmp/counts"
  done
done
echo 'passed'
