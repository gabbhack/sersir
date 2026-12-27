#!/bin/bash
# S16: Coordinated 4-SHA candidate manifest & verification (A41, A107).
# Strictly separates exact candidate verification from 4-main observation and
# `latest` compiler checks. Never mutates repository manifests.
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
usage:
  candidate.sh record <manifest> <sersir> <json> <msgpack> <postcard> [--core-sha SHA]
  candidate.sh observe-main <manifest> <sersir> <json> <msgpack> <postcard>
  candidate.sh check <manifest> <sersir> <json> <msgpack> <postcard> [--check-manifests] [--check-core-ci]
  candidate.sh selftest [sersir] <json> <msgpack> <postcard>
EOF
  exit 2
}

pinned_nimony_sha() {
  local core=$1
  sed -n 's/^[[:space:]]*pinned) revision=\([a-f0-9]\{40\}\).*/\1/p' "$core/tools/nimony.sh" | head -n 1
}

protocol_version_of() {
  local core=$1
  sed -n 's/^[[:space:]]*SersirProtocolVersion\* = \([0-9][0-9]*\).*/\1/p' "$core/src/sersir/protocol.nim" | head -n 1
}

adapter_protocol_of() {
  local repo=$1
  local boundary
  boundary=$(find "$repo/src" -maxdepth 2 -name boundary.nim | head -n 1)
  if [[ -z $boundary ]]; then
    echo "missing boundary.nim in $repo" >&2
    return 1
  fi
  sed -n 's/.*SersirProtocolVersion != \([0-9][0-9]*\).*/\1/p' "$boundary" | head -n 1
}

require_clean_repo() {
  local name=$1 repo=$2
  local dirty
  dirty=$(git -C "$repo" status --porcelain)
  if [[ -n $dirty ]]; then
    echo "candidate: dirty working tree in $name ($repo):" >&2
    echo "$dirty" >&2
    return 1
  fi
}

write_manifest() {
  local mode=$1 out=$2 core=$3 json=$4 mp=$5 pc=$6 explicit_core_sha=${7:-}
  local c_sha j_sha m_sha p_sha nim_sha proto core_pin_sha
  c_sha=$(git -C "$core" rev-parse HEAD)
  j_sha=$(git -C "$json" rev-parse HEAD)
  m_sha=$(git -C "$mp" rev-parse HEAD)
  p_sha=$(git -C "$pc" rev-parse HEAD)
  nim_sha=$(pinned_nimony_sha "$core")
  proto=$(protocol_version_of "$core")

  if [[ -n $explicit_core_sha ]]; then
    core_pin_sha=$explicit_core_sha
  else
    core_pin_sha=$c_sha
    local parent changed_files j_pin m_pin p_pin
    parent=$(git -C "$core" rev-parse --verify HEAD~1 2>/dev/null || true)
    if [[ -n $parent ]]; then
      changed_files=$(git -C "$core" diff --name-only "$parent" "$c_sha")
      if [[ $changed_files == ".github/workflows/ci.yml" ]]; then
        j_pin=$(extract_nimble_core_sha "$json/sersir_json.nimble")
        m_pin=$(extract_nimble_core_sha "$mp/sersir_msgpack.nimble")
        p_pin=$(extract_nimble_core_sha "$pc/sersir_postcard.nimble")
        if [[ $j_pin == "$parent" && $m_pin == "$parent" && $p_pin == "$parent" ]]; then
          core_pin_sha=$parent
        fi
      fi
    fi
  fi

  if [[ $mode == candidate ]]; then
    require_clean_repo sersir "$core" || return 1
    require_clean_repo sersir_json "$json" || return 1
    require_clean_repo sersir_msgpack "$mp" || return 1
    require_clean_repo sersir_postcard "$pc" || return 1
  fi

  mkdir -p "$(dirname "$out")"
  cat > "$out" <<EOF
MODE=$mode
PROTOCOL_VERSION=$proto
NIMONY_TRACK=pinned
NIMONY_SHA=$nim_sha
SERSIR_SHA=$c_sha
SERSIR_CORE_SHA=$core_pin_sha
SERSIR_JSON_SHA=$j_sha
SERSIR_MSGPACK_SHA=$m_sha
SERSIR_POSTCARD_SHA=$p_sha
SERSIR_BRANCH=$(git -C "$core" rev-parse --abbrev-ref HEAD)
SERSIR_JSON_BRANCH=$(git -C "$json" rev-parse --abbrev-ref HEAD)
SERSIR_MSGPACK_BRANCH=$(git -C "$mp" rev-parse --abbrev-ref HEAD)
SERSIR_POSTCARD_BRANCH=$(git -C "$pc" rev-parse --abbrev-ref HEAD)
SERSIR_ORIGIN=$(git -C "$core" remote get-url origin 2>/dev/null || echo local)
SERSIR_JSON_ORIGIN=$(git -C "$json" remote get-url origin 2>/dev/null || echo local)
SERSIR_MSGPACK_ORIGIN=$(git -C "$mp" remote get-url origin 2>/dev/null || echo local)
SERSIR_POSTCARD_ORIGIN=$(git -C "$pc" remote get-url origin 2>/dev/null || echo local)
EOF
}

check_sha_match() {
  local label=$1 expected=$2 actual=$3
  if [[ $actual != "$expected" ]]; then
    echo "candidate: SHA mismatch for $label: expected=$expected actual=$actual" >&2
    return 1
  fi
}

extract_workflow_ref() {
  local yml=$1 repo_slug=$2
  awk -v slug="$repo_slug" '
    $0 ~ "repository:[[:space:]]*" slug "$" { found=1; next }
    found && $0 ~ /^[[:space:]]*ref:[[:space:]]*[a-f0-9]{40}/ {
      sub(/^[[:space:]]*ref:[[:space:]]*/, ""); sub(/[[:space:]].*$/, ""); print; exit
    }
  ' "$yml"
}

extract_nimble_core_sha() {
  local nimble=$1
  sed -n 's/.*sersir#\([a-f0-9]\{40\}\).*/\1/p' "$nimble" | head -n 1
}

cmd_check() {
  local manifest=$1 core=$2 json=$3 mp=$4 pc=$5
  shift 5
  local check_manifests=0 check_core_ci=0
  while [[ $# -gt 0 ]]; do
    case $1 in
      --check-manifests) check_manifests=1 ;;
      --check-core-ci) check_core_ci=1 ;;
      *) echo "candidate: unknown option: $1" >&2; return 2 ;;
    esac
    shift
  done

  if [[ ! -f $manifest ]]; then
    echo "candidate: manifest not found: $manifest" >&2
    return 1
  fi

  local MODE='' PROTOCOL_VERSION='' NIMONY_TRACK='' NIMONY_SHA=''
  local SERSIR_SHA='' SERSIR_CORE_SHA='' SERSIR_JSON_SHA='' SERSIR_MSGPACK_SHA='' SERSIR_POSTCARD_SHA=''
  # shellcheck disable=SC1090
  source "$manifest"

  if [[ $MODE != candidate ]]; then
    echo "candidate: refusing non-candidate manifest (expected=candidate actual=$MODE); 4-main observation is not a release check" >&2
    return 1
  fi
  local eff_track=${NIMONY_TRACK_OVERRIDE:-$NIMONY_TRACK}
  if [[ $eff_track != pinned ]]; then
    echo "candidate: refusing compiler track '$eff_track' (expected=pinned actual=$eff_track); latest compiler is observation only" >&2
    return 1
  fi

  local actual_nim actual_proto
  actual_nim=$(pinned_nimony_sha "$core")
  check_sha_match "nimony(tools/nimony.sh)" "$NIMONY_SHA" "$actual_nim" || return 1

  actual_proto=$(protocol_version_of "$core")
  if [[ $actual_proto != "$PROTOCOL_VERSION" || $actual_proto != "4" ]]; then
    echo "candidate: protocol mismatch in sersir: expected=$PROTOCOL_VERSION actual=$actual_proto" >&2
    return 1
  fi
  for pair in "sersir_json:$json" "sersir_msgpack:$mp" "sersir_postcard:$pc"; do
    local name=${pair%%:*} repo=${pair#*:} ap
    ap=$(adapter_protocol_of "$repo") || return 1
    if [[ $ap != "$PROTOCOL_VERSION" ]]; then
      echo "candidate: protocol mismatch in $name: expected=$PROTOCOL_VERSION actual=$ap" >&2
      return 1
    fi
  done

  require_clean_repo sersir "$core" || return 1
  require_clean_repo sersir_json "$json" || return 1
  require_clean_repo sersir_msgpack "$mp" || return 1
  require_clean_repo sersir_postcard "$pc" || return 1

  check_sha_match sersir "$SERSIR_SHA" "$(git -C "$core" rev-parse HEAD)" || return 1
  check_sha_match sersir_json "$SERSIR_JSON_SHA" "$(git -C "$json" rev-parse HEAD)" || return 1
  check_sha_match sersir_msgpack "$SERSIR_MSGPACK_SHA" "$(git -C "$mp" rev-parse HEAD)" || return 1
  check_sha_match sersir_postcard "$SERSIR_POSTCARD_SHA" "$(git -C "$pc" rev-parse HEAD)" || return 1

  # Acyclic release pin verification:
  # - Stage A (--check-manifests): all 3 adapters (*.nimble & ci.yml) pin expected core SHA
  #   (${SERSIR_CORE_SHA:-$SERSIR_SHA}).
  # - Stage B (--check-core-ci): sersir/.github/workflows/ci.yml pins the 3 adapter SHAs.
  # - Combined (--check-manifests --check-core-ci): SERSIR_CORE_SHA is the frozen core commit
  #   pinned by adapters and SERSIR_SHA is its CI-only pin-refresh descendant (only ci.yml changed).
  if [[ $check_manifests -eq 1 ]]; then
    local expected_core_pin=${SERSIR_CORE_SHA:-$SERSIR_SHA}
    if [[ $expected_core_pin != "$SERSIR_SHA" ]]; then
      if ! git -C "$core" merge-base --is-ancestor "$expected_core_pin" "$SERSIR_SHA"; then
        echo "candidate: SERSIR_CORE_SHA is not an ancestor of SERSIR_SHA: expected=$expected_core_pin actual=$SERSIR_SHA" >&2
        return 1
      fi
      local changed_files
      changed_files=$(git -C "$core" diff --name-only "$expected_core_pin" "$SERSIR_SHA")
      if [[ $changed_files != ".github/workflows/ci.yml" ]]; then
        echo "candidate: core CI bump changed non-CI files ($changed_files) between $expected_core_pin and $SERSIR_SHA" >&2
        return 1
      fi
    fi
    for pair in "sersir_json:$json" "sersir_msgpack:$mp" "sersir_postcard:$pc"; do
      local name=${pair%%:*} repo=${pair#*:}
      check_sha_match "$name/ci.yml->sersir" "$expected_core_pin" "$(extract_workflow_ref "$repo/.github/workflows/ci.yml" "gabbhack/sersir")" || return 1
      check_sha_match "$name/$name.nimble->sersir" "$expected_core_pin" "$(extract_nimble_core_sha "$repo/$name.nimble")" || return 1
    done
  fi

  if [[ $check_core_ci -eq 1 ]]; then
    local core_ci="$core/.github/workflows/ci.yml"
    check_sha_match "sersir/ci.yml->sersir_json" "$SERSIR_JSON_SHA" "$(extract_workflow_ref "$core_ci" "gabbhack/sersir_json")" || return 1
    check_sha_match "sersir/ci.yml->sersir_msgpack" "$SERSIR_MSGPACK_SHA" "$(extract_workflow_ref "$core_ci" "gabbhack/sersir_msgpack")" || return 1
    check_sha_match "sersir/ci.yml->sersir_postcard" "$SERSIR_POSTCARD_SHA" "$(extract_workflow_ref "$core_ci" "gabbhack/sersir_postcard")" || return 1
  fi

  echo "candidate OK: protocol=$PROTOCOL_VERSION nimony=$NIMONY_SHA sersir=$SERSIR_SHA json=$SERSIR_JSON_SHA msgpack=$SERSIR_MSGPACK_SHA postcard=$SERSIR_POSTCARD_SHA"
}

cmd_selftest() {
  local core=$1 json=$2 mp=$3 pc=$4
  local tmp
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' RETURN

  # A41: record candidate and 4-main observation without mutating any repo.
  write_manifest candidate "$tmp/candidate.env" "$core" "$json" "$mp" "$pc"
  write_manifest observe-main "$tmp/observe.env" "$core" "$json" "$mp" "$pc"
  cmd_check "$tmp/candidate.env" "$core" "$json" "$mp" "$pc"

  # Separation: observe-main must be rejected as a release candidate.
  if cmd_check "$tmp/observe.env" "$core" "$json" "$mp" "$pc" > "$tmp/obs.log" 2>&1; then
    echo "selftest FAIL: observe-main was accepted as a release candidate" >&2
    return 1
  fi
  grep -Fq "expected=candidate actual=observe-main" "$tmp/obs.log"

  # Separation: latest compiler track must be rejected as a release verification.
  if NIMONY_TRACK_OVERRIDE=latest cmd_check "$tmp/candidate.env" "$core" "$json" "$mp" "$pc" > "$tmp/lat.log" 2>&1; then
    echo "selftest FAIL: latest compiler track was accepted" >&2
    return 1
  fi
  grep -Fq "expected=pinned actual=latest" "$tmp/lat.log"

  # A107: substitute one repo with a DIFFERENT commit SHA having IDENTICAL src/.
  git clone -q "$json" "$tmp/json_same_src"
  git -C "$tmp/json_same_src" commit --allow-empty -q -m "A107: synthetic commit with identical src"
  local orig_json alt_json
  orig_json=$(git -C "$json" rev-parse HEAD)
  alt_json=$(git -C "$tmp/json_same_src" rev-parse HEAD)
  [[ $orig_json != "$alt_json" ]]
  git -C "$tmp/json_same_src" diff --quiet "$orig_json" "$alt_json" -- src/

  if cmd_check "$tmp/candidate.env" "$core" "$tmp/json_same_src" "$mp" "$pc" > "$tmp/a107.log" 2>&1; then
    echo "selftest FAIL: substituted same-src commit was accepted" >&2
    return 1
  fi
  grep -Fq "expected=$orig_json actual=$alt_json" "$tmp/a107.log"
  echo "selftest A107 (same-src different-commit repo) blocked: $(cat "$tmp/a107.log")"

  # A107 acyclic release pins:
  # Stage A (positive): all 3 adapters pin frozen core SHA -> --check-manifests MUST PASS.
  for pair in "core:$core" "json:$json" "mp:$mp" "pc:$pc"; do
    git clone -q "${pair#*:}" "$tmp/m_${pair%%:*}"
  done
  local mc_sha mj_sha mm_sha mp_sha
  mc_sha=$(git -C "$tmp/m_core" rev-parse HEAD)
  for pair in "json:sersir_json" "mp:sersir_msgpack" "pc:sersir_postcard"; do
    local dir="$tmp/m_${pair%%:*}" pkg="${pair#*:}"
    sed -i "s|sersir#[a-f0-9]\{40\}|sersir#$mc_sha|g" "$dir/$pkg.nimble"
    sed -i "/repository: gabbhack\/sersir$/{n;s/ref: [a-f0-9]\{40\}/ref: $mc_sha/;}" "$dir/.github/workflows/ci.yml"
    git -C "$dir" add "$pkg.nimble" .github/workflows/ci.yml
    git -C "$dir" commit -q -m "Update core pins for S16 verification"
  done
  write_manifest candidate "$tmp/stageA.env" "$tmp/m_core" "$tmp/m_json" "$tmp/m_mp" "$tmp/m_pc"
  cmd_check "$tmp/stageA.env" "$tmp/m_core" "$tmp/m_json" "$tmp/m_mp" "$tmp/m_pc" --check-manifests
  echo "selftest A107 (Stage A aligned adapter manifests) PASSED"

  # Stage A (negative): drift one adapter's .nimble to a same-src different core commit -> MUST FAIL.
  git clone -q "$tmp/m_json" "$tmp/m_json_drift"
  local fake_core_sha="1111111111111111111111111111111111111111"
  sed -i "s|sersir#[a-f0-9]\{40\}|sersir#$fake_core_sha|g" "$tmp/m_json_drift/sersir_json.nimble"
  git -C "$tmp/m_json_drift" add sersir_json.nimble
  git -C "$tmp/m_json_drift" commit -q -m "Drift nimble core pin for S16 verification"
  write_manifest candidate "$tmp/stageA_drift.env" "$tmp/m_core" "$tmp/m_json_drift" "$tmp/m_mp" "$tmp/m_pc"
  if cmd_check "$tmp/stageA_drift.env" "$tmp/m_core" "$tmp/m_json_drift" "$tmp/m_mp" "$tmp/m_pc" --check-manifests > "$tmp/m_nimble_bad.log" 2>&1; then
    echo "selftest FAIL: drifted nimble pin was accepted" >&2
    return 1
  fi
  grep -Fq "expected=$mc_sha actual=$fake_core_sha" "$tmp/m_nimble_bad.log"
  echo "selftest A107 (drifted nimble pin) blocked: $(cat "$tmp/m_nimble_bad.log")"

  # Stage B (positive): CI-only bump commit on sersir pinning the 3 adapter SHAs ->
  # write_manifest detects SERSIR_CORE_SHA=$mc_sha automatically without manual edits!
  mj_sha=$(git -C "$tmp/m_json" rev-parse HEAD)
  mm_sha=$(git -C "$tmp/m_mp" rev-parse HEAD)
  mp_sha=$(git -C "$tmp/m_pc" rev-parse HEAD)
  sed -i "/repository: gabbhack\/sersir_json$/{n;s/ref: [a-f0-9]\{40\}/ref: $mj_sha/;}" "$tmp/m_core/.github/workflows/ci.yml"
  sed -i "/repository: gabbhack\/sersir_msgpack$/{n;s/ref: [a-f0-9]\{40\}/ref: $mm_sha/;}" "$tmp/m_core/.github/workflows/ci.yml"
  sed -i "/repository: gabbhack\/sersir_postcard$/{n;s/ref: [a-f0-9]\{40\}/ref: $mp_sha/;}" "$tmp/m_core/.github/workflows/ci.yml"
  git -C "$tmp/m_core" add .github/workflows/ci.yml
  git -C "$tmp/m_core" commit -q -m "Update adapter pins in ci.yml for S16 verification"
  write_manifest candidate "$tmp/stageB.env" "$tmp/m_core" "$tmp/m_json" "$tmp/m_mp" "$tmp/m_pc"
  grep -Fq "SERSIR_CORE_SHA=$mc_sha" "$tmp/stageB.env"
  cmd_check "$tmp/stageB.env" "$tmp/m_core" "$tmp/m_json" "$tmp/m_mp" "$tmp/m_pc" --check-manifests --check-core-ci
  echo "selftest A107 (Stage B CI-only bump + adapter manifests) PASSED"

  # Stage B (negative): add an empty same-src commit to m_json so sersir/ci.yml drifts -> MUST FAIL.
  git -C "$tmp/m_json" commit --allow-empty -q -m "Synthetic adapter commit with identical src"
  local new_mj
  new_mj=$(git -C "$tmp/m_json" rev-parse HEAD)
  write_manifest candidate "$tmp/stageB_drift.env" "$tmp/m_core" "$tmp/m_json" "$tmp/m_mp" "$tmp/m_pc"
  grep -Fq "SERSIR_CORE_SHA=$mc_sha" "$tmp/stageB_drift.env"
  if cmd_check "$tmp/stageB_drift.env" "$tmp/m_core" "$tmp/m_json" "$tmp/m_mp" "$tmp/m_pc" --check-core-ci > "$tmp/m_ci_bad.log" 2>&1; then
    echo "selftest FAIL: drifted sersir/ci.yml pin was accepted" >&2
    return 1
  fi
  grep -Fq "expected=$new_mj actual=$mj_sha" "$tmp/m_ci_bad.log"
  echo "selftest A107 (drifted sersir/ci.yml pin) blocked: $(cat "$tmp/m_ci_bad.log")"

  # Verify original 4 repos had zero mutations throughout selftest (A41).
  require_clean_repo sersir "$core" || return 1
  require_clean_repo sersir_json "$json" || return 1
  require_clean_repo sersir_msgpack "$mp" || return 1
  require_clean_repo sersir_postcard "$pc" || return 1
  echo "S16 candidate selftest PASSED (A41, A107)"
}

case ${1:-} in
  record)
    if [[ $# -eq 6 ]]; then
      write_manifest candidate "$2" "$3" "$4" "$5" "$6"
    elif [[ $# -eq 8 && $7 == "--core-sha" ]]; then
      write_manifest candidate "$2" "$3" "$4" "$5" "$6" "$8"
    else
      usage
    fi
    ;;
  observe-main)
    [[ $# -eq 6 ]] || usage
    write_manifest observe-main "$2" "$3" "$4" "$5" "$6"
    ;;
  check)
    [[ $# -ge 6 && $# -le 8 ]] || usage
    shift
    cmd_check "$@"
    ;;
  selftest)
    if [[ $# -eq 4 ]]; then
      cmd_selftest "${SERSIR:-.}" "$2" "$3" "$4"
    elif [[ $# -eq 5 ]]; then
      cmd_selftest "$2" "$3" "$4" "$5"
    else
      usage
    fi
    ;;
  *) usage ;;
esac
