#!/bin/sh
# nimpretty is a Nim tool. Check the result with Nimony before committing.
set -eu
cd "${2:-$(dirname "$0")/..}"
mode=${1:---check}
case "$mode" in
  --write|--check) ;;
  *) echo "usage: $0 [--check|--write] [package]" >&2; exit 2 ;;
esac
pretty=${NIMPRETTY:-nimpretty}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
status=0
set -- src tests bench
for dir in tools examples; do
  if [ -d "$dir" ]; then set -- "$@" "$dir"; fi
done
find "$@" -path bench/compile/out -prune -o -type f -name '*.nim' -print > "$tmp/files"
while IFS= read -r file; do
  rm -f "$tmp/out.nim"
  "$pretty" --indent:2 --maxLineLen:120 --out:"$tmp/out.nim" "$file" </dev/null
  if ! cmp -s "$file" "$tmp/out.nim"; then
    if [ "$mode" = --write ]; then
      cp "$tmp/out.nim" "$file"
    else
      echo "needs formatting: $file" >&2
      status=1
    fi
  fi
done < "$tmp/files"
exit "$status"
