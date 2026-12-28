#!/bin/bash
# Each fenced example is an independent client. Run from a package root.
set -euo pipefail
core=$(cd "$(dirname "$0")/.." && pwd)
paths=(--path:"$core/src" --path:"$core/tests")
if [[ $PWD != "$core" ]]; then paths+=(--path:"$PWD/src"); fi
if [[ $# == 2 && $1 == --json ]]; then
  paths+=(--path:"$2/src")
elif [[ $# != 0 ]]; then
  echo "usage: $0 [--json JSON_CHECKOUT]" >&2
  exit 2
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
count=0
git ls-files -z '*.md' > "$work/docs"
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
    example="$dir/example$line"
    if [[ $PWD == "$core" ]]; then
      if grep -q 'import sersir, sersir_json' "$example.nim"; then
        if [[ $# == 0 ]]; then
          echo "$doc:$line: JSON example belongs to integration (--json PATH)"
          continue
        fi
      elif [[ $# != 0 ]]; then
        continue
      fi
    fi
    echo "$doc:$line"
    for backend in c n; do
      "${NIMONY:-nimony}" --silentMake "$backend" -r "${paths[@]}" --nimcache:"$work/cache" \
        "$example.nim" > "$work/output" || { cat "$work/output" >&2; exit 1; }
      if [[ -f $example.out ]]; then diff -u "$example.out" "$work/output"; fi
    done
    count=$((count+1))
  done < "$work/lines"
done < "$work/docs"
(( count > 0 )) || { echo 'no executable examples found' >&2; exit 1; }
echo "$count examples on C and native"
