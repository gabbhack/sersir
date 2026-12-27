# Compile and runtime benchmarks

Benchmarks are **manual only**. Use an idle machine with consistent CPU
performance, not GitHub-hosted runners. The [study driver](study.nim) is
compiled with Nimony in a temporary directory, outside the measurements.

Run from the core root on Linux x86-64. Use the [pinned Nimony build](../../tools/nimony.sh)
(0.6.5, `e5cbbd77`) on `PATH` or set `NIMONY` to its absolute executable path.
`tools/ci.sh bench` runs the [core fixture](../codecs.nim) on C and native in
release mode. It checks outputs and allocations, prints results to stdout and
discards the build cache. No adapters required.

See the [0.4c layout comparison](layouts.md) for merged 0.4b, manual and
annotated models. `study.sh memory --paired --layouts` adds the third arm on the
same after pins. `study.sh memory-report` checks the layout flags and reports
paired deltas and generated sizes.

Use the [memory manager matrix](memory.md) for the **0.4a.3 vs 0.4b**
[comparison](propagation.md). It pairs complete revision triplets and keeps
stock timings separate from counters. The runners below keep adapter revisions fixed unless
you explicitly [pair two compatible sets](#compare-protocol-versions). The historical
defaults target Protocol 2. For Protocol 3 or Protocol 4 set `--core-ref`, `--json-ref` and
`--msgpack-ref` together and use a matching `--base-ref` for paired runs. For 0.2–0.4a.3 use the old harness.

## Compare revisions

Use Bash, GNU coreutils and findutils, tar, Git, GCC, Nimony's `validator` and
sibling [JSON](https://github.com/gabbhack/sersir_json) and
[MessagePack](https://github.com/gabbhack/sersir_msgpack) clones. The runners
export **committed** sources to temporary trees. Override checkout roots
with `--sersir`, `--sersir-json`, `--sersir-msgpack` (not `src` directories).

Use a fresh directory under ignored `bench/compile/out/` for each run. Fetch
`origin/main` in each clone first. For a smoke test set `reps=1`.

```bash
b=bench/compile
mkdir -p "$b/out"
out=$(mktemp -d "$b/out/run.XXXXXXXX")
refs=(--base-ref 04bd9c8718e2cd415cfd23434e9f70331131fe33 --core-ref 0377f7d)
reps=3
"$b/study.sh" run project "$out/build" --paired "${refs[@]}" --cases plain both --reps "$reps"
"$b/study.sh" summary "$out/build/after" --cols ms mad low high
"$b/study.sh" compare "$out/build/before" "$out/build/after"
"$b/study.sh" runtime "$out/runtime" "${refs[@]}" --fixtures core traversal --reps "$reps"
"$b/study.sh" compare "$out/runtime"
```

`--paired` primes independent trees and alternates the order of whole
repetitions. `study.sh runtime` always pairs revisions. By default both sides use the same
adapter commits. Replay with the full commit IDs from `meta.json` rather
than moving refs. Defaults:

| Revision | `study.sh run` | `study.sh runtime` |
|---|---|---|
| `--base-ref` (paired only) | `04bd9c8` | `04bd9c8` |
| `--core-ref` | `04bd9c8` | `HEAD` |
| `--json-ref` | `dee690a` | `dee690a` |
| `--msgpack-ref` | `10e800b` | `10e800b` |

`study.sh runtime` builds once per revision, backend and fixture, then alternates
execution order. The defaults are `core`, `owned-keys`, `slice-keys`, `mp`
and `json` (populated wide, mixed and variant readers). Add
[traversal](traversal.nim) for JSON sequences and named tables, a MessagePack
integer-keyed map and a fixed-array read. Both revisions use the harness's
traversal and generated reader fixtures. Each time is the median of seven
batches; operation and allocation counts cover all seven. These are
[instrumented release builds](#measurements).

## Smoke-test current checkouts

To check the driver locally against matching Protocol 3 or Protocol 4 checkouts, use their
current commits instead of the historical defaults. From the core root:

```bash
b=bench/compile
out=$(mktemp -d)
"$b/study.sh" run project "$out/project" --backends check --reps 1 \
  --core-ref HEAD --json-ref HEAD --msgpack-ref HEAD \
  --cases json mp both test-json test-mp
"$b/study.sh" summary "$out/project" --cols new_out need defer binding stdops
```

Use this to check warm-up, plugin answers and sample completeness, not elapsed
time. The order page exercises `Opt`; `test-mp` also decodes tables. Use C
and native separately to check the resulting programs.

## Compare protocol versions

Resolve each source set as a unit. This historical example matches an early
Protocol 3 candidate against Protocol 2. Use the same `b` and a fresh `out`
as above; choose an available logical CPU for `taskset`. Postcard requires a
sibling clone or `--sersir-postcard PATH`. The other fixtures do not need
that checkout.

```bash
cpu=14
base=(--base-ref 0377f7d --base-json-ref 43afa65 --base-msgpack-ref f3eee91)
rc=(--core-ref e13a887 --json-ref fdf7c3f --msgpack-ref 6d0e572)
post=(--base-postcard-ref eed529c --postcard-ref af44a76)
"$b/study.sh" run project "$out/project" --paired "${base[@]}" "${rc[@]}" \
  --cases plain both --backends c n --jobs 4 --reps 5
"$b/study.sh" run scale "$out/scale" --paired "${base[@]}" "${rc[@]}" \
  --cases flat1 flat16 flat64 wide128 choices8 mixed64 depth8 both16 --backends check --jobs 4 --reps 5
"$b/study.sh" compare "$out/project/before" "$out/project/after"
"$b/study.sh" compare "$out/scale/before" "$out/scale/after" --phase first --column nimsem_mib
"$b/study.sh" runtime "$out/run" "${base[@]}" "${rc[@]}" "${post[@]}" \
  --cpu "$cpu" --reps 8 --compare-allocations \
  --fixtures sequences postcard core owned-keys slice-keys mp hotpaths records traversal json streamwrite
"$b/study.sh" compare "$out/run"
"$b/study.sh" runtime "$out/scan" --base-ref e13a887 "${rc[@]}" \
  --cpu "$cpu" --reps 8 --after-scan fast --fixtures hotpaths records streamwrite
"$b/study.sh" compare "$out/scan"
```

- Both compile metadata files record the **ordered pair**, run ID and arm.
  The comparator rejects unrelated runs, reversed or repeated arms and different settings.
  Keep adapter commits fixed to attribute changes to one core commit.
- `study.sh runtime` checks hashes of the benchmark sources, timer and counter on both
  sides. The format implementation and test adapter may differ. Use
  `--compare-allocations` only to report stable differences between arms;
  operation counts, checksums and within-arm allocation counts must still match.
  `meta.json` records the case names for each runtime fixture once both arms
  and both backends agree. `compare` requires each declared case for every
  backend, revision and repetition. For archives without `cases`, only surviving
  series and the declared fixtures can be checked.
  These checks are not a substitute for wire fixtures or the release matrix.
- `sequences` reads 8 and 1024 integers in all three formats. `streamwrite`
  verifies every byte before timing a fresh JSON string stream per document;
  lengths include quotes and straddle the 4096-byte buffer boundary. The counts
  include the stream itself. `--after-scan fast` selects the optional JSON
  scanner only on the second arm; `words` additionally disables SIMD. Use
  the same source revisions for this control and make sure they support the flags.
- Run memory-manager comparisons separately with `study.sh memory`. The timers above
  use an instrumented allocator. Run the evidence tests with
  `bench/compile/study.sh test` (synthetic inputs only, no timings).
- Run variant constructor-cost measurements (S11 / A28) with
  `bench/compile/study.sh variants OUT --core-ref HEAD --json-ref HEAD --msgpack-ref HEAD --models 10+0 9+1 8+2 5+5 0+10 --backends check c n --reps 3`
  (add `--flattenable` for 1.0 schemas with explicit `flattenable` child records).
  It counts `Row` and `Part*` `oconstr` nodes separately from `.s.nif`, alongside
  plugin `body_bytes`, `out_bytes`, `sem_bytes`, executable size, wall time and
  peak RSS, and records exact compiler diagnostics for unsupported shapes.

## Build costs

Use the variables above. For a single revision, omit `--paired` and
`--base-ref`. The `cold` and `probe` examples use the default adapter pins.

```bash
"$b/study.sh" run scale "$out/scale" --paired "${refs[@]}" --reps "$reps" \
  --cases flat1 flat16 wide16 wideread128 mixed64 choices8
"$b/study.sh" compare "$out/scale/before" "$out/scale/after" --phase first --column sem_bytes
"$b/study.sh" run cold "$out/cold" --core-ref 0377f7d --reps "$reps"
"$b/study.sh" run probe "$out/probe" --core-ref 0377f7d --reps "$reps"
"$b/study.sh" summary "$out/cold" "$out/probe"
```

Clean builds include a host plugin build even for unused markers. Reuse
matching project and stdlib caches. Compare `local` with `split` to see if
moving codec calls into a stable, non-generic module reduces client edit
cost. Compare `wide` and `choices` to isolate [generated reader](../../docs/design.md#generated-readers)
size and downstream compiler work. First use excludes plugin compilation;
it cannot predict the cost of a clean build.

## What runs

- **project**: [order page](domain.nim), separate model and consumer modules.
  `plain` constructs the same values without Sersir. `core` adds `sersir/core`.
  `tiny` adds an unused two-line plugin to `plain`. `marker` imports the
  public API and marks the types. `imports` also imports both adapters.
  `json`, `mp`, `both` write and read a populated page. `test-json` and
  `test-mp` build each adapter's actual `tests/tmodels.nim` as `app.nim`
  and run its assertions (clean only; these tests do different work).
- **cold**: `plain` and `both` with empty project **and** stdlib caches,
  including nested host builds. No OS page-cache flush.
- **probe**: `parser` makes the unused `tiny` plugin link `nimparser.parseStmt`.
  `local` and `split` run identical two-format calls in a non-generic procedure
  in the main module or a separate `transport` module.
- **scale**: [one generated consumer](cases.nim). JSON read + write unless
  noted. `flatN`: N four-int records; `bareN` / `unusedN`: same declarations
  without codecs, plain / marked. `wideN`: one record of N ints. `callsN`:
  N pairs of call sites, one type. `depthN`: N linked value types, four
  fields each, root calls only. `choicesN`: read N independent boolean
  `case` blocks with one conditional int each. `writeN` / `readN`: one
  direction (`wideread128` / `widewrite128` for the wide record).
  `mpN` / `bothN`: other formats. `explicitN` / `batchN`:
  `{.serialize.}` write-only (with `skipSerializeIf(omit)`) / `{.deserialize.}` read-only (with `defaultValue: 0`) models. `aliasesN`: one extra spelling
  per field. `hooksN`: paired `{.serde.}` models with `defaultValue: 0` and `validate(nonNeg)` on every field.
  `mixed64`: read 16 repetitions of `int`, `uint8`, `bool`, `string`.
  Calls force specialization, not throughput: results are discarded and
  empty input maps can yield `Err`. Only the edit sentinel is checked here.

## Cache protocol

Each suite has a private `--stdcache`, `--nimcache` and `XDG_CACHE_HOME`.
Except for `cold`, an untimed build per backend primes stdlib and host
artifacts. Default: four jobs per build. Independent trials never overlap.
Shuffle backend/case pairs per repetition (default seed 303).

- `clean`: delete project cache, build. `noop`: rebuild without writing
  sources. `client`: change a trailing `echo` literal, keeping codec input
  locations fixed. `schema`: add `retry*: int` to `Page[T]`, leave the
  client untouched. Verify the sentinel, wire lengths and a decoded field.
- `first`: restore an import-only project snapshot for that backend and
  format, then add all models and calls. The plugin executable and imports
  are warm, model outputs absent. This includes changes to live code, not
  just expansion. Subsequent edits change only the trailing sentinel.
- `hit`: retain all plugin answers. `miss`: delete **only** the `.out.nif`
  files added at first use. `flat16` also tests removing just flag or body
  answers, including their declaration requests. `check` adds `need`:
  remove only `needtypes` replies. Shuffle these edits within
  each trial. Compare `miss` with `hit`, **not** `first`, to isolate the
  cost of rerunning plugins and writing answers with the same live code.
  This is a diagnostic intervention, not a normal rebuild or a proposed cache.

`--backends c` or `--backends n` selects a single backend. Run
`--backends check` separately for frontend-only measurements; it cannot
verify binaries. `--cc-o0` adds `--opt:none` for C. Otherwise the compiler
uses its defaults (`-O1` for GCC). See [cases.nim](cases.nim) for sizes.

For GCC attribution, `"$b/study.sh" gcc-probe > "$out/gcc.txt"` uses the
fixed default pins. It profiles the generated 128-field reader and writer
with `-ftime-report`, then alternates three direct `gcc -O1` compilations of
each input with and without `-fno-tree-dse`. Compiler passes can nest. This
control does not measure runtime or link time.

## Data contract

`study.sh run` and `study.sh runtime` write `meta.json` and `raw.csv`. Compile runs include
tool hashes, command, machine, one row per timed compiler invocation and `logs/` with the
original profiles. Both halves of a `--paired` compilation must come from the
same invocation (matching `run_id` and ordered `pair` pins), in `before`,
`after` arm order even for identical revisions. Regenerate older paired
metadata that lacks a run ID or arm. Two standalone runs still support comparison
with fixed adapters. All three source revisions are required. `study.sh summary` rejects missing or duplicate compile samples.
`study.sh compare` checks compile settings, tools and adapter revisions or, for
runtime pairs, repetitions, operations, checksums and allocation counts.
Measurements must be finite nonnegative decimals without digit separators.
Counts (including tool invocations and byte sizes) must be whole decimal integers.
Statistics: median, median absolute deviation (`mad`), minimum and maximum.
No trimming. Change = after / before − 1.

- `ms`: monotonic wall time from spawning Nimony to exit; includes profiling,
  excludes generation, cleanup, inspection and execution. The driver starts the
  executable directly with an isolated cache environment, drains stdout and
  stderr together and enforces the deadline in the parent. Other time columns
  are `--profile` sums in ms by command across all outer nifmake DAGs;
  `_n` is the invocation count. These times overlap; **do not sum to wall**.
  `--report` alone omits stdlib jobs. `pluginbuild` includes nested validation
  and host compilation; plugin execution is inside `nimsem`.
- `<tool>_mib`: maximum reported RSS for one command of that kind across
  the outer DAGs (MiB, not cumulative; GiB converted at the precision reported by nifmake). `rss_bound_mib` is the maximum
  **upper bound** computed by nifmake from overlapping jobs, not an observed
  peak for the whole process tree. Zero means no peak was reported.
- `new_out` / `out_bytes`: new or rewritten top-level plugin answers, not
  requests, cache hits or an exact process trace. The driver reads the first
  `stmts` identifier in a BIF v5 request and the root tag of its reply,
  skipping the `unusedname` and `dependency` sidecars. Names in arguments
  and nested expressions cannot select an operation or change cache eviction.
  Counters distinguish `needtypes` (`need`), `deferexpansion` (`defer`), final `flag`,
  `marker`, `derive`, `binding`, `key_literal`, `read`, `write` and `stdops`
  answers. `stdops` counts completed `optSome`, `tableLookup` and `tableStore`
  calls, not `need` or `defer` replies. `binding` counts `ssBindExpr`,
  `ssCheckBinding`, `ssCheckVia` and `ssCheckViaCycle`. `body_bytes` covers only final read/write answers.
  `sem_bytes`: main `.s.nif` bytes, **not** total project size or executable
  size. These counters are specific to these inputs and compiler; paths and
  source locations can affect byte counts.

## Measurements

`tools/ci.sh bench` builds release C and native with
`-d:nimTypeNames`. [counted.nim](../counted.nim) includes the stock
atomic ARC strategy and exposes the current thread's allocator counter in the
benchmark **only**. Counts include blocks freed during the loop, unlike live
heap size. Time: median of seven batches after warm-up; checksums keep work
observable. These are instrumented microbenchmarks, not throughput guarantees.

The [Packed fixture](../codecs.nim) measures concrete and generic `{.serde.}`
models on four fields with a short inline label. It also measures writes to a growing
output sequence. Do not extrapolate to longer text, escaped data or errors.

### Reused writer buffers

Run `tools/ci.sh bench ../sersir_json` and `tools/ci.sh bench ../sersir_msgpack`
with the [integration revisions](../../.github/workflows/ci.yml). The following
counts held on both C and native for seven batches of 10,000 writes after
warm-up on Nimony `e5cbbd77`. Each adapter uses its own fixed record.
The runners check the result and fail on any allocation in the reused path.

| Record | Fresh output, allocator calls | Reused output, allocator calls |
|---|---:|---:|
| JSON | 210,000 | 0 |
| MessagePack | 280,000 | 0 |

The JSON stream reader also reuses its scalar buffer and lends
plain text to `readChars` until the callback returns. It still copies bytes
from the refill buffer. Escaped text can require separate storage.

The MessagePack reader now initializes a checked cursor with `out`.
Inspection of release code on Linux amd64 found that C eliminated a
whole-cursor copy. Native still copied the temporary. Do not infer native
speedups from the parameter mode. See the [earlier error propagation
study](propagation.md) for the cost of switching to
`.raises` and the [benchmark method](memory.md) for matched
memory manager comparisons.

### End-to-end costs

The [0.6 comparison](https://github.com/gabbhack/sersir/pull/13) revisited
seven complete-message workloads from the earlier study. Both arms use
native `.raises`. The comparison measures the combined changes since 0.4c,
including resource checks. It cannot isolate exception overhead.

Across C and native and all four memory managers, five alternating pairs
per workload showed identical allocation counts on each matched pair.
All 7,078,752 tracked resources were released after collection. YRC deferred
17,136 of those releases. The fixtures cover acyclic objects on success,
late field errors and trailing data after construction.

CPU time for C JSON tree reads increased by 7.8–19.9% across the four
manager medians. Late JSON failures increased by 3.6–18.7%. These timings
include process setup and shutdown. Host contention widened the wall-time
ranges. Repeat on an idle host before budgeting latency. The allocation
savings above apply to repeated writes and scoped stream reads.

## Historical evidence

The merge of [PR #5](https://github.com/gabbhack/sersir/pull/5) preserves
the 0.3 build and decoder studies, their full recipes, compiler probes and
raw data. With full Git history, extract that snapshot **outside** the
checkout and recompute the tables with the current Nimony driver, without rerunning the benchmarks:

```bash
archive=$(mktemp -d)
git archive 6d71096ca51e5cb4ff94bad6328bb002e2906720 | tar -x -C "$archive"
b=bench/compile
r=$archive/$b
"$b/study.sh" summary "$r"/results/* --cols ms mad low high
for suite in scale mixed project control; do
  "$b/study.sh" compare "$r/decoder-results/$suite-before" "$r/decoder-results/$suite-after"
done
"$b/study.sh" compare "$r/decoder-results/runtime"
```
