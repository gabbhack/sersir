#!/bin/bash
# Run standalone and fenced examples as independent clients from a package root.
set -euo pipefail
core=$(cd "$(dirname "$0")/.." && pwd)
paths=(--path:"$core/src")
if [[ $PWD != "$core" ]]; then paths+=(--path:"$PWD/src"); fi
json=false
msgpack=false
if [[ $# -ge 2 && $1 == --json ]]; then
  json=true
  paths+=(--path:"$2/src")
  shift 2
fi
if "$json" && [[ $# == 2 && $1 == --msgpack ]]; then
  msgpack=true
  paths+=(--path:"$2/src")
  shift 2
fi
if [[ $# != 0 ]]; then
  echo "usage: $0 [--json JSON_CHECKOUT [--msgpack MSGPACK_CHECKOUT]]" >&2
  exit 2
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
count=0
run_example() {
  local source=$1 label=$2 backend
  if [[ $PWD == "$core" ]]; then
    if grep -Eq '^[[:space:]]*(from|import)[[:space:]]+([^#]*[,[:space:]])?sersir_json([/,[:space:]]|$)' "$source"; then
      if ! "$json"; then
        echo "$label: JSON example belongs to integration (--json PATH)"
        return
      fi
      if ! "$msgpack" && grep -Eq '^[[:space:]]*(from|import)[[:space:]]+([^#]*[,[:space:]])?sersir_msgpack([/,[:space:]]|$)' "$source"; then
        echo "$label: add --msgpack PATH for the cross-format example"
        return
      fi
    elif "$json"; then
      return
    fi
  fi
  echo "$label"
  for backend in c n; do
    "${NIMONY:-nimony}" --silentMake "$backend" -r "${paths[@]}" --nimcache:"$work/cache" \
      "$source" > "$work/output" || { cat "$work/output" >&2; exit 1; }
    if [[ -f ${source%.nim}.out ]]; then diff -u "${source%.nim}.out" "$work/output"; fi
  done
  count=$((count+1))
}

for source in examples/*.nim; do
  if [[ -f $source ]]; then run_example "$source" "$source"; fi
done
# Run the tutorial clients against the module readers assemble from the guide.
if [[ $PWD == "$core" ]] && ! "$json"; then
  awk '
    NR==FNR { source=source $0 "\n"; next }
    /^```nimrod$/ { part=1; chunk=""; next }
    part && /^```$/ {
      if (!index(source, chunk)) {
        print "docs/adapters.md:" FNR " differs from examples/words.nim" > "/dev/stderr"
        exit 1
      }
      printf "%s", chunk
      part=0
    }
    part { chunk=chunk $0 "\n" }
  ' examples/words.nim docs/adapters.md > "$work/words.nim"
  paths+=(--path:"$work")
fi
git ls-files -z '*.md' 'site/*.md.in' > "$work/docs"
if [[ $PWD == "$core" ]]; then git ls-files -z 'src/*.nim' >> "$work/docs"; fi
while IFS= read -r -d '' doc; do
  # A skipped example can share its line number with a different document.
  dir=$(mktemp -d "$work/doc.XXXXXXXX")
  awk -v dir="$dir" '
    # Strip only the doc prefix, preserving Nim indentation and source line numbers.
    FILENAME ~ /[.]nim$/ && !sub(/^[[:space:]]*## ?/, "") {
      if (start) { print "Broken doc example: " FILENAME ":" NR > "/dev/stderr"; exit 1 }
      code=""; next
    }
    /^```(nim|nimony)$/ { start=NR; code=dir "/example" NR; next }
    start && /^```$/ { close(code ".nim"); print start; start=0; next }
    start { print > (code ".nim"); next }
    code && /^Output: `.*`$/ { print substr($0, 10, length($0)-10) > (code ".out") }
    NF { code="" }
    END { if (start) { print "Unclosed example: " FILENAME ":" start > "/dev/stderr"; exit 1 } }
  ' "$doc" > "$work/lines"
  while read -r line; do
    run_example "$dir/example$line.nim" "$doc:$line"
  done < "$work/lines"
done < "$work/docs"
(( count > 0 )) || { echo 'no executable examples found' >&2; exit 1; }
echo "$count examples on C and native"
