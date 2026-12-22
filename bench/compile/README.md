# Compile and runtime benchmarks

[Baseline](../../docs/compile-time.md) · [Decoder results](../../docs/decoders.md) · [Compiler reproducers](nimony)

Linux x86-64, Python 3.12+ (standard library), Git, GCC and a full Nimony
build including `validator`. The runners export committed sources into
separate temporary trees, not the working copies. The historical defaults
are the merged 0.2 revisions below.

| Repository | Revision |
|---|---|
| `gabbhack/sersir` | `8a346ae` |
| `gabbhack/sersir_json` | `b09a919` |
| `gabbhack/sersir_msgpack` | `a135e87` |
| `nim-lang/nimony` | `e5cbbd77` (0.6.5) |

## Compare revisions

From the core root with sibling adapter checkouts and `nimony` on `PATH`.
Use fresh subdirectories of the ignored `bench/compile/out/` directory.

```bash
b=bench/compile
mkdir -p "$b/out"
out=$(mktemp -d "$b/out/run.XXXXXXXX")
refs=(--base-ref origin/main --core-ref HEAD --json-ref origin/main --msgpack-ref origin/main)
python3 "$b/run.py" project "$out/build" --paired "${refs[@]}" --cases both --reps 3
python3 "$b/compare.py" "$out/build/before" "$out/build/after"
python3 "$b/runtime.py" "$out/runtime" "${refs[@]}" --fixtures core traversal
python3 "$b/compare.py" "$out/runtime"
```

`--base-ref` selects the core baseline for `run.py --paired` and `runtime.py`.
`--core-ref` selects the candidate (compile default: merged 0.2; runtime: `HEAD`).
Both sides use the same adapter revisions. For exact replay, pass the full
commit IDs recorded in `meta.json` instead of branch names.

`runtime.py --fixtures` accepts `core`, `owned-keys`, `slice-keys`, `mp`, `json`
and [traversal](traversal.nim). The default runs the original five. Traversal
checks JSON sequence and named-table round trips, a MessagePack integer-keyed
map round trip and a fixed-array read. Both revisions use the harness copy.

## Compare decoders (0.3b)

Recompute from [checked-in samples](decoder-results), without Nimony:

```bash
b=bench/compile
r=$b/decoder-results
for suite in scale mixed project control; do
  python3 "$b/compare.py" "$r/$suite-before" "$r/$suite-after"
done
python3 "$b/compare.py" "$r/scale-before" "$r/scale-after" --phase first --column sem_bytes
python3 "$b/compare.py" "$r/runtime"
```

`compare.py` checks compile settings, tool hashes, adapter revisions and
sample counts. For runtime pairs it checks repetitions, checksums and
allocation counts. Change = after / before − 1. Negative means less.

To rerun from the core root with sibling checkouts and the pinned compiler:

```bash
b=bench/compile
out=$(mktemp -d)
ref=11b7eca  # use HEAD to evaluate another committed change
for v in before after; do
  rev=8a346ae
  if [ "$v" = after ]; then rev=$ref; fi
  python3 "$b/run.py" scale "$out/scale-$v" --core-ref "$rev" --reps 3 \
    --cases flat1 flat16 wide16 wide64 wideread128 wide128 choices2 choices4 choices6 choices8
  python3 "$b/run.py" scale "$out/mixed-$v" --core-ref "$rev" --reps 3 --cases mixed64
  python3 "$b/run.py" project "$out/project-$v" --core-ref "$rev" --reps 3 --cases both
done
python3 "$b/run.py" scale "$out/control" --paired --core-ref "$ref" --reps 6 \
  --cases flat1 flat16 wide16 choices2
python3 "$b/compare.py" "$out/control/before" "$out/control/after"
python3 "$b/runtime.py" "$out/runtime" --core-ref "$ref" --reps 7
python3 "$b/compare.py" "$out/runtime"
```

`--paired` primes two independent trees, then alternates
which revision goes first in each repetition. `mixed64` reads a JSON record
with 16 repetitions of `int`, `uint8`, `bool`, `string`.

`runtime.py` builds the existing core, JSON (both key modes) and MessagePack
benchmarks and three populated JSON readers. It uses the stock release flags
and counting allocator, builds once per revision/backend and alternates
execution order. Each CSV time is the fixture's median of seven inner samples;
allocation and operation counts cover all seven. Checks run in release too.

## Run the 0.3a baseline

From the core root with sibling adapter checkouts. Override roots with
`--sersir`, `--sersir-json`, `--sersir-msgpack` (not their `src` directories).
Supply `NIMONY=/absolute/path/to/nimony/bin/nimony` or use the pinned CI builder:

```bash
# Optional bootstrap in Bash; downloads Nim and Nimony.
source tools/nimony.sh pinned

# Smoke: includes a real schema edit and runtime checks outside the timer.
b=bench/compile
out=$(mktemp -d)
python3 "$b/run.py" project "$out/smoke" --cases plain both --backends n --reps 1
python3 "$b/summary.py" "$out/smoke"
```

Full study (serial, several minutes). Every output directory must be new.
`check` is also available as a frontend-only backend; it cannot verify binaries.

```bash
python3 "$b/run.py" project "$out/project"
python3 "$b/run.py" cold "$out/cold" --reps 3
python3 "$b/run.py" scale "$out/scale-n" --backends n
python3 "$b/run.py" scale "$out/scale-c" --backends c --reps 3 \
  --cases flat1 flat16 flat32 wide128 read16 write16 mp16 both16 choices6
python3 "$b/run.py" probe "$out/probe"
python3 "$b/run.py" scale "$out/scale-check" --backends check \
  --cases flat16 hooks16 wide128 choices8
width=(--backends c --reps 3 --cases wide16 wide64 wideread128 widewrite128)
python3 "$b/run.py" scale "$out/width-c" "${width[@]}"
python3 "$b/run.py" scale "$out/width-o0" "${width[@]}" wide128 --cc-o0
python3 "$b/summary.py" "$out"/{project,cold,probe,scale-*,width-*}
```

Recompute from the checked-in data without Nimony:

```bash
b=bench/compile
python3 "$b/summary.py" "$b"/results/* --cols ms mad low high
python3 "$b/summary.py" "$b"/results/scale-n --case flat16 \
  --cols ms nimsem new_out need flag read write body_bytes sem_bytes
```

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
- **scale**: [one generated consumer](cases.py). JSON read + write unless
  noted. `flatN`: N four-int records; `bareN` / `unusedN`: same declarations
  without codecs, plain / marked. `wideN`: one record of N ints. `callsN`:
  N pairs of call sites, one type. `depthN`: N linked value types, four
  fields each, root calls only. `choicesN`: read N independent boolean
  `case` blocks with one conditional int each. `writeN` / `readN`: one
  direction (`wideread128` / `widewrite128` for the wide record).
  `mpN` / `bothN`: other formats. `explicitN` / `batchN`:
  `deriveSerde` per model / once for all. `aliasesN`: one extra spelling
  per field. `hooksN`: omit predicate and literal default on every field.
  Calls force specialization, not throughput: results are discarded and
  empty input maps can yield `Err`. Only the edit sentinel is checked here.

## Cache protocol

Each suite has a private `--stdcache`, `--nimcache` and `XDG_CACHE_HOME`.
Except for `cold`, an untimed build per backend primes stdlib and host
artifacts. Jobs within a build: four. Independent trials never overlap.
Shuffle backend/case pairs per repetition (seed 303). Use the same paths.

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

`--cc-o0` adds `--opt:none` for C. Otherwise this study uses Nimony defaults
(`-O1` for GCC). Run `width-c` alongside `scale-c`: the latter already
includes `wide128`. Use `--cases` to select a subset; see `cases.py` for sizes.

For GCC attribution on the same host, run `python3 "$b/gcc_probe.py"`.
It generates a 128-field reader and writer, profiles each main C file once
with `-ftime-report`, then alternates three direct `gcc -O1` compilations
per setting, with and without `-fno-tree-dse`. The two settings use the same
input file. [Output](results/width-c/gcc.txt) is separate from build timings;
compiler passes can nest. This control does not measure runtime or link time.

## Data contract

`meta.json` records tool hashes, machine, revisions, command and design.
`raw.csv` has one row per successful timed compiler invocation. Local `logs/`
contains the original profiles, including untimed setup. Failures abort;
`summary.py` rejects missing or duplicate samples. Statistics: median, median
absolute deviation (`mad`), `low` and `high`. No trimming.

- `ms`: monotonic wall time from spawning Nimony to exit; includes profiling,
  excludes generation, cleanup, inspection and execution. Other time columns
  are `--profile` sums in ms by command across all outer nifmake DAGs;
  `_n` is the invocation count. These times overlap; **do not sum to wall**.
  `--report` alone omits stdlib jobs. `pluginbuild` includes nested validation
  and host compilation; plugin execution is inside `nimsem`.
- `new_out` / `out_bytes`: new or rewritten top-level plugin answers, not
  requests, cache hits or an exact process trace. The pinned BIF string pool
  identifies `needtypes` (`need`), `deferexpansion` (`defer`), final `flag`,
  `derive`, `binding`, `read` and `write` answers. `body_bytes` covers only
  final read/write answers. `sem_bytes`: main `.s.nif` bytes, **not** total
  project size or executable size. These counters are specific to these inputs
  and compiler; paths and source locations can affect byte counts.

## Independent regression check

Optional, not timed. In the supplied `sersir-0.3a.zip` (SHA-256
`7605e23fb5ffb9f4d13ba05f1f8e80b1fd9f7d8247ef85e63e1f3a8aade0eb19`),
run the unpacked suite against the three pinned checkout **roots**:

```bash
bash handoff/regression/run.sh "$core" "$json" "$msgpack"
```

Observed 186/186 passes, 93 per backend. No suite files are needed to run
the benchmarks or recompute the tables.
