#!/bin/bash
# S17: 3 isolated Pnak installs + 4th combined 3-adapter install + bad-pin control (A42, A70).
# Uses isolated bare git remotes (default /tmp/sersir-1.0/pnak-remotes) and GIT_CONFIG_GLOBAL
# insteadOf mapping so Pnak resolves standard GitHub URLs deterministically offline,
# with ZERO --path overrides and ZERO sibling checkouts in any consumer project.
set -euo pipefail

if [[ $# -lt 4 ]]; then
  echo "usage: $0 <sersir> <sersir_json> <sersir_msgpack> <sersir_postcard> [--remotes-dir DIR] [--log-dir DIR]" >&2
  exit 2
fi

core=$(cd "$1" && pwd)
json=$(cd "$2" && pwd)
mp=$(cd "$3" && pwd)
pc=$(cd "$4" && pwd)
shift 4

remotes=/tmp/sersir-1.0/pnak-remotes
logdir=""
while [[ $# -gt 0 ]]; do
  case $1 in
    --remotes-dir) remotes=$2; shift 2 ;;
    --log-dir) logdir=$2; shift 2 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

compiler=$(realpath "$(command -v "${NIMONY:-nimony}")")
pnak=$(dirname "$compiler")/pnak
if [[ ! -x $pnak ]]; then
  echo "pnak binary not found next to compiler: $pnak" >&2
  exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

rm -rf "$remotes"
mkdir -p "$remotes"
if [[ -n $logdir ]]; then
  mkdir -p "$logdir"
fi

# 1. Stage bare mirrors of the 4 exact candidate commits (never touching source repos).
core_sha=$(git -C "$core" rev-parse HEAD)
json_src_sha=$(git -C "$json" rev-parse HEAD)
mp_src_sha=$(git -C "$mp" rev-parse HEAD)
pc_src_sha=$(git -C "$pc" rev-parse HEAD)

git clone --bare -q "$core" "$remotes/sersir.git"
git -C "$remotes/sersir.git" symbolic-ref HEAD refs/heads/candidate 2>/dev/null || true
git -C "$remotes/sersir.git" update-ref refs/heads/candidate "$core_sha"

stage_adapter() {
  local name=$1 src=$2 pin_core=$3 out_ref=$4
  local work="$tmp/stage_${name}_${out_ref}"
  git clone -q "$src" "$work"
  sed -i "s|sersir#[a-f0-9]\{40\}|sersir#$pin_core|g" "$work/$name.nimble"
  if [[ -n $(git -C "$work" status --porcelain) ]]; then
    git -C "$work" add "$name.nimble"
    git -C "$work" commit -q -m "S17: закрепить локальный кандидат ядра для проверки Pnak"
  fi
  if [[ ! -d "$remotes/$name.git" ]]; then
    git init --bare -q "$remotes/$name.git"
  fi
  git -C "$work" push -q "$remotes/$name.git" "HEAD:refs/heads/$out_ref"
  git -C "$work" rev-parse HEAD
}

json_pin_sha=$(stage_adapter sersir_json "$json" "$core_sha" candidate)
mp_pin_sha=$(stage_adapter sersir_msgpack "$mp" "$core_sha" candidate)
pc_pin_sha=$(stage_adapter sersir_postcard "$pc" "$core_sha" candidate)

# Also publish a second commit on sersir.git with IDENTICAL src/ for A42/A107 negative control.
git clone -q "$core" "$tmp/stage_bad_core"
git -C "$tmp/stage_bad_core" commit --allow-empty -q -m "S17: контрольный коммит с идентичным src для проверки неверного пина"
bad_core_sha=$(git -C "$tmp/stage_bad_core" rev-parse HEAD)
git -C "$tmp/stage_bad_core" diff --quiet "$core_sha" "$bad_core_sha" -- src/
git -C "$tmp/stage_bad_core" push -q "$remotes/sersir.git" "HEAD:refs/heads/bad-pin"
bad_json_sha=$(stage_adapter sersir_json "$json" "$bad_core_sha" bad-pin)

gitconfig="$tmp/pnak.gitconfig"
cat > "$gitconfig" <<EOF
[url "file://$remotes/sersir.git"]
  insteadOf = https://github.com/gabbhack/sersir
[url "file://$remotes/sersir_json.git"]
  insteadOf = https://github.com/gabbhack/sersir_json
[url "file://$remotes/sersir_msgpack.git"]
  insteadOf = https://github.com/gabbhack/sersir_msgpack
[url "file://$remotes/sersir_postcard.git"]
  insteadOf = https://github.com/gabbhack/sersir_postcard
EOF

save_log() {
  local name=$1 file=$2
  if [[ -n $logdir && -f $file ]]; then
    cp "$file" "$logdir/$name"
  fi
}

# 2. Three isolated consumer projects (A42): one per adapter, NO --path, NO sibling checkouts.
run_isolated() {
  local adapter=$1 adapter_sha=$2 adapter_repo=$3 need_counted=$4
  local cdir="$tmp/consumer_$adapter"
  mkdir -p "$cdir"
  printf 'requires "https://github.com/gabbhack/%s#%s"\n' "$adapter" "$adapter_sha" > "$cdir/app.nimble"

  (
    cd "$cdir"
    GIT_CONFIG_GLOBAL="$gitconfig" "$pnak" pin app.nimble
    GIT_CONFIG_GLOBAL="$gitconfig" "$pnak" fetch
  ) > "$tmp/${adapter}_pnak.log" 2>&1

  local actual_core actual_adapter
  actual_core=$(git -C "$cdir/deps/sersir" rev-parse HEAD)
  actual_adapter=$(git -C "$cdir/deps/$adapter" rev-parse HEAD)
  if [[ $actual_core != "$core_sha" ]]; then
    echo "FAIL $adapter: core SHA mismatch expected=$core_sha actual=$actual_core" >&2
    return 1
  fi
  if [[ $actual_adapter != "$adapter_sha" ]]; then
    echo "FAIL $adapter: adapter SHA mismatch expected=$adapter_sha actual=$actual_adapter" >&2
    return 1
  fi
  # Ensure ONLY the requested adapter + sersir were installed
  local dep_count
  dep_count=$(find "$cdir/deps" -mindepth 1 -maxdepth 1 -type d | wc -l)
  if [[ $dep_count -ne 2 ]]; then
    echo "FAIL $adapter: expected 2 deps (sersir + $adapter), got $dep_count" >&2
    return 1
  fi

  cp "$adapter_repo/tests/installed.nim" "$cdir/installed.nim"
  local extra_flags=()
  if [[ $need_counted == yes ]]; then
    cp "$adapter_repo/bench/counted.nim" "$cdir/counted.nim"
    extra_flags=(-d:nimTypeNames --mm:./counted.nim)
  fi

  # Zero --path flags: must resolve solely through Pnak's nimony.paths!
  for backend in c n; do
    if ! (
      cd "$cdir"
      if [[ $need_counted == yes ]]; then
        "$compiler" --silentMake "$backend" -r -d:release -d:nimTypeNames --mm:./counted.nim installed.nim
      else
        "$compiler" --silentMake "$backend" -r -d:release installed.nim
      fi
    ) >> "$tmp/${adapter}_run.log" 2>&1; then
      echo "FAIL $adapter ($backend):" >&2
      cat "$tmp/${adapter}_run.log" >&2
      return 1
    fi
  done

  save_log "${adapter}.pnak.nif" "$cdir/pnak.nif"
  save_log "${adapter}.nimony.paths" "$cdir/nimony.paths"
  save_log "${adapter}.pnak.log" "$tmp/${adapter}_pnak.log"
  save_log "${adapter}.run.log" "$tmp/${adapter}_run.log"
  echo "isolated consumer OK: $adapter core=$actual_core adapter=$actual_adapter (c & n, no --path)"
}

run_isolated sersir_json "$json_pin_sha" "$json" yes
run_isolated sersir_msgpack "$mp_pin_sha" "$mp" yes
run_isolated sersir_postcard "$pc_pin_sha" "$pc" no

# 3. Fourth combined consumer project (A70): ALL 3 adapters installed simultaneously, NO --path!
comb="$tmp/consumer_combined"
mkdir -p "$comb"
cat > "$comb/app.nimble" <<EOF
requires "https://github.com/gabbhack/sersir_json#$json_pin_sha"
requires "https://github.com/gabbhack/sersir_msgpack#$mp_pin_sha"
requires "https://github.com/gabbhack/sersir_postcard#$pc_pin_sha"
EOF

(
  cd "$comb"
  GIT_CONFIG_GLOBAL="$gitconfig" "$pnak" pin app.nimble
  GIT_CONFIG_GLOBAL="$gitconfig" "$pnak" fetch
) > "$tmp/combined_pnak.log" 2>&1

# Verify SINGLE sersir core in dependency graph & deps/ directory
sersir_lock_count=$(grep -c 'sersir"' "$comb/pnak.nif" || true)
if [[ $sersir_lock_count -ne 1 ]]; then
  echo "FAIL combined: expected exactly 1 sersir entry in pnak.nif, got $sersir_lock_count" >&2
  cat "$comb/pnak.nif" >&2
  exit 1
fi
comb_core=$(git -C "$comb/deps/sersir" rev-parse HEAD)
comb_json=$(git -C "$comb/deps/sersir_json" rev-parse HEAD)
comb_mp=$(git -C "$comb/deps/sersir_msgpack" rev-parse HEAD)
comb_pc=$(git -C "$comb/deps/sersir_postcard" rev-parse HEAD)
[[ $comb_core == "$core_sha" ]] || { echo "FAIL combined core: expected=$core_sha actual=$comb_core" >&2; exit 1; }
[[ $comb_json == "$json_pin_sha" ]] || { echo "FAIL combined json: expected=$json_pin_sha actual=$comb_json" >&2; exit 1; }
[[ $comb_mp == "$mp_pin_sha" ]] || { echo "FAIL combined mp: expected=$mp_pin_sha actual=$comb_mp" >&2; exit 1; }
[[ $comb_pc == "$pc_pin_sha" ]] || { echo "FAIL combined pc: expected=$pc_pin_sha actual=$comb_pc" >&2; exit 1; }
dep_count=$(find "$comb/deps" -mindepth 1 -maxdepth 1 -type d | wc -l)
[[ $dep_count -eq 4 ]] || { echo "FAIL combined: expected 4 deps, got $dep_count" >&2; exit 1; }

cp "$core/tests/pnak_combined.nim" "$comb/combined.nim"
for mode in "c" "c -d:release" "n" "n -d:release"; do
  (
    cd "$comb"
    "$compiler" --silentMake $mode -r combined.nim
  ) >> "$tmp/combined_run.log" 2>&1
done

save_log "combined.pnak.nif" "$comb/pnak.nif"
save_log "combined.nimony.paths" "$comb/nimony.paths"
save_log "combined.pnak.log" "$tmp/combined_pnak.log"
save_log "combined.run.log" "$tmp/combined_run.log"
echo "combined 4th consumer OK: single core=$comb_core (c/n debug+release, no --path)"

# 4. Intentional bad-pin negative control (A42 / A107):
# Adapter pins bad_core_sha (identical src/, different commit SHA!) while expected is core_sha.
if SERSIR="$core" NIMONY="$compiler" \
    PNAK_GIT_CONFIG="$gitconfig" \
    PNAK_ADAPTER_SPEC="https://github.com/gabbhack/sersir_json#$bad_json_sha" \
    "$json/tests/pnak.sh" > "$tmp/badpin.log" 2>&1; then
  echo "FAIL bad-pin control: pnak.sh accepted wrong core SHA ($bad_core_sha != $core_sha)" >&2
  exit 1
fi
grep -Fq "expected=$core_sha" "$tmp/badpin.log"
grep -Fq "actual=$bad_core_sha" "$tmp/badpin.log"
save_log "badpin.log" "$tmp/badpin.log"
echo "bad-pin negative control OK: $(cat "$tmp/badpin.log")"

# Also run each adapter's own tests/pnak.sh directly against the staged candidate mirror!
for pair in \
  "sersir_json:$json:$json_pin_sha" \
  "sersir_msgpack:$mp:$mp_pin_sha" \
  "sersir_postcard:$pc:$pc_pin_sha"; do
  IFS=: read -r name repo pin_sha <<< "$pair"
  SERSIR="$core" NIMONY="$compiler" \
    PNAK_GIT_CONFIG="$gitconfig" \
    PNAK_ADAPTER_SPEC="https://github.com/gabbhack/$name#$pin_sha" \
    "$repo/tests/pnak.sh" > "$tmp/${name}_direct_pnak.log" 2>&1
  save_log "${name}.direct_pnak.log" "$tmp/${name}_direct_pnak.log"
  echo "adapter tests/pnak.sh OK: $name"
done

if [[ -n $logdir ]]; then
  cat > "$logdir/summary.env" <<EOF
CORE_SHA=$core_sha
BAD_CORE_SHA=$bad_core_sha
JSON_SRC_SHA=$json_src_sha
JSON_MIRROR_SHA=$json_pin_sha
MSGPACK_SRC_SHA=$mp_src_sha
MSGPACK_MIRROR_SHA=$mp_pin_sha
POSTCARD_SRC_SHA=$pc_src_sha
POSTCARD_MIRROR_SHA=$pc_pin_sha
EOF
fi
echo "S17 PNAK MATRIX PASSED (A42, A70)"
