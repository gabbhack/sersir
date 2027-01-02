#!/bin/bash
# Shared entry point; use the checked-out core, not a package installed globally.
set -euo pipefail
SERSIR=$(cd "$(dirname "$0")/.." && pwd)
export SERSIR
bench_check() (
  local pkg=$1 tmp
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  local name=""
  if [[ -f "$pkg/sersir.nimble" ]]; then name=sersir
  elif [[ -f "$pkg/sersir_json.nimble" ]]; then name=sersir_json
  elif [[ -f "$pkg/sersir_msgpack.nimble" ]]; then name=sersir_msgpack
  elif [[ -f "$pkg/sersir_postcard.nimble" ]]; then name=sersir_postcard
  else
    echo "bench-check: unrecognized package directory: $pkg" >&2
    return 1
  fi
  case $name in
    sersir)
      "${NIMONY:-nimony}" --silentMake check -d:nimTypeNames --mm:"$pkg/bench/counted.nim" \
        --nimcache:"$tmp/codecs" --path:"$pkg/src" --path:"$pkg/tests" --path:"$pkg/bench" \
        "$pkg/bench/codecs.nim"
      "${NIMONY:-nimony}" --silentMake check --nimcache:"$tmp/study" \
        --path:"$pkg/src" --path:"$pkg/bench/compile" "$pkg/bench/compile/study.nim"
      "${NIMONY:-nimony}" --silentMake check --nimcache:"$tmp/selftest" \
        --path:"$pkg/src" --path:"$pkg/bench/compile" "$pkg/bench/compile/selftest.nim"
      ;;
    sersir_json)
      for f in strings shortstrings hotpaths records skipallocs twitter; do
        "${NIMONY:-nimony}" --silentMake check -d:nimTypeNames --mm:"$pkg/bench/counted.nim" \
          --nimcache:"$tmp/$f" --path:"$SERSIR/src" --path:"$pkg/src" --path:"$pkg/bench" \
          "$pkg/bench/$f.nim"
      done
      for f in strictjson checktwitter; do
        "${NIMONY:-nimony}" --silentMake check --nimcache:"$tmp/$f" \
          --path:"$SERSIR/src" --path:"$pkg/src" --path:"$pkg/bench" "$pkg/bench/$f.nim"
      done
      ;;
    sersir_msgpack)
      for f in records containers skipallocs; do
        "${NIMONY:-nimony}" --silentMake check -d:nimTypeNames --mm:"$pkg/bench/counted.nim" \
          --nimcache:"$tmp/$f" --path:"$SERSIR/src" --path:"$pkg/src" --path:"$pkg/bench" \
          "$pkg/bench/$f.nim"
      done
      ;;
    sersir_postcard)
      "${NIMONY:-nimony}" --silentMake check -d:nimTypeNames --mm:"$SERSIR/bench/counted.nim" \
        --nimcache:"$tmp/records" --path:"$SERSIR/src" --path:"$pkg/src" --path:"$SERSIR/bench" \
        "$pkg/bench/records.nim"
      ;;
  esac
  echo "bench-check OK: $name"
)

case ${1:-} in
  test)
    cd "${2:-$SERSIR}"
    if [[ -f sersir.nimble ]]; then export SERSIR=$PWD; fi
    "$SERSIR/tools/format.sh" --check "$PWD"
    # Each suite runs check, C and native in debug/release, then negative cases.
    tests/check.sh
    "$SERSIR/tools/examples.sh"
    bench_check "$PWD"
    ;;
  bench-check)
    pkg=$(cd "${2:-$SERSIR}" && pwd)
    bench_check "$pkg"
    ;;
  integration)
    json=$(cd "${2:?JSON checkout}" && pwd)
    msgpack=$(cd "${3:?MessagePack checkout}" && pwd)
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    fixtures=("$SERSIR"/tests/integration/*.nim)
    paths=(--path:"$SERSIR/src" --path:"$SERSIR/tests" --path:"$json/src" --path:"$msgpack/src")
    if [[ -n ${4:-} ]]; then
      postcard=$(cd "$4" && pwd)
      fixtures+=("$SERSIR"/tests/integration/positional/*.nim)
      paths+=(--path:"$postcard/src")
      "$SERSIR/tests/guards/check.sh" "$json" "$msgpack" "$postcard"
    fi
    for test in "${fixtures[@]}"; do
      echo "$test"
      for mode in check c 'c -d:release' n 'n -d:release'; do
        read -r -a flags <<< "$mode"
        "${NIMONY:-nimony}" --silentMake "${flags[@]}" -r --nimcache:"$tmp/cache" "${paths[@]}" "$test"
      done
    done
    (cd "$SERSIR" && tools/examples.sh --json "$json" --msgpack "$msgpack")
    "${NIMONY:-nimony}" --silentMake check --nimcache:"$tmp/mm" \
      --path:"$SERSIR/src" --path:"$SERSIR/tests" --path:"$json/src" --path:"$msgpack/src" \
      --path:"$SERSIR/bench/compile/mm" "$SERSIR/bench/compile/mm/app.nim"
    "${NIMONY:-nimony}" --silentMake check -d:sersirLayouts --nimcache:"$tmp/mm_layouts" \
      --path:"$SERSIR/src" --path:"$SERSIR/tests" --path:"$json/src" --path:"$msgpack/src" \
      --path:"$SERSIR/bench/compile/mm" "$SERSIR/bench/compile/mm/app.nim"
    "$0" test "$json"
    "$0" test "$msgpack"
    if [[ -n ${4:-} ]]; then "$0" test "$postcard"; fi
    ;;
  docs|site)
    if [[ $# != 4 && ( $1 == site || $# != 1 ) ]]; then
      echo "usage: $0 docs [JSON MSGPACK POSTCARD] | site JSON MSGPACK POSTCARD" >&2
      exit 2
    fi
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    # Keep one project root so Dagon can link types across package boundaries.
    cp -R "$SERSIR/src" "$tmp/src"
    driver="$tmp/src/api.nim"
    printf '## - [Sersir](sersir.html)\n## - [Symbol index](theindex.html)\n' > "$driver"
    if [[ $# == 4 ]]; then
      # Dagon lists declarations where they are defined, not on re-exporting facades.
      adapter_docs() {
        local repo=$1 name=$2
        shift 2
        cp -R "$repo/src/$name" "$tmp/src/"
        {
          head -n 1 "$repo/src/$name.nim"
          echo '##'
          printf '## - %s\n' "$@"
          tail -n +2 "$repo/src/$name.nim"
        } > "$tmp/src/$name.nim"
        echo "## - [$name]($name.html)" >> "$driver"
      }
      adapter_docs "$2" sersir_json '[Read a document](sersir_json/views.html)' \
        '[Write a document](sersir_json/writer.html)' '[Stream JSON](sersir_json/io.html)'
      adapter_docs "$3" sersir_msgpack '[Decode bytes](sersir_msgpack/reader.html)' \
        '[Encode values](sersir_msgpack/writer.html)' '[Inspect a document](sersir_msgpack/value.html)' \
        '[Extensions and timestamps](sersir_msgpack/wire.html)'
      adapter_docs "$4" sersir_postcard '[Decode bytes](sersir_postcard/reader.html)' \
        '[Encode values](sersir_postcard/writer.html)'
      echo 'import sersir_json, sersir_json/io, sersir_msgpack, sersir_msgpack/value, sersir_postcard' >> "$driver"
    fi
    echo 'import sersir, sersir/[binary, conformance, keys, maps, series]' >> "$driver"
    (cd "$tmp/src" && "${NIMONY:-nimony}" --silentMake doc --path:. --nimcache:../cache --outdir:../html api.nim)
    test -s "$tmp/html/theindex.html"
    grep -q 'class="moduledoc"' "$tmp/html/sersir.html"
    grep -q 'class="moduledoc"' "$tmp/html/sersir/plugin/markers.html"
    for module in binary borrow codecs conformance core derive errors keys maps numbers plugin/markers protocol series; do
      grep -q 'class="doc"' "$tmp/html/sersir/$module.html" || { echo "Missing API docs: $module" >&2; exit 1; }
    done
    (cd "$tmp/html" && shopt -s globstar && LC_ALL=C awk -f "$SERSIR/tools/doclinks.awk" -- **/*.html)
    if [[ $1 == site ]]; then
      "${NIMONY:-nimony}" --silentMake c --nimcache:"$tmp/build" -o:"$tmp/assemble" "$SERSIR/tools/site.nim"
      "$tmp/assemble" "$tmp" "$SERSIR" "$2" "$3" "$4"
      output="$SERSIR/nimcache/site"
      mkdir -p "$SERSIR/nimcache"
      if [[ -d $output ]]; then mv "$output" "$tmp/previous"; fi
      mv "$tmp/site" "$output"
      echo "Built $output"
    else
      mkdir -p "$SERSIR/nimcache/docs"
      cp -R "$tmp/html/." "$SERSIR/nimcache/docs/"
      echo "Open $SERSIR/nimcache/docs/sersir.html"
    fi
    ;;
  bench) (cd "${2:-$SERSIR}" && bench/run.sh) ;;
  candidate)
    shift
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    "${NIMONY:-nimony}" --silentMake c --nimcache:"$tmp/cache" -o:"$tmp/candidate" "$SERSIR/tools/candidate.nim"
    "$tmp/candidate" "$@"
    ;;
  pnak)
    shift
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    "${NIMONY:-nimony}" --silentMake c --nimcache:"$tmp/cache" -o:"$tmp/pnak_matrix" "$SERSIR/tests/pnak_matrix.nim"
    "$tmp/pnak_matrix" "$@"
    ;;
  *) echo "usage: $0 {test [package]|bench-check [package]|docs [JSON MSGPACK POSTCARD]|site JSON MSGPACK POSTCARD|bench [package]|integration JSON MSGPACK [POSTCARD]|candidate ...|pnak ...}" >&2; exit 2 ;;
esac
