# Compile and runtime benchmarks

Run `tools/ci.sh bench` from the core root to time the
[core codecs](../codecs.nim) on C and native. Both `bench/run.sh` and
`study.sh runtime` time **instrumented release builds** with allocation
counting enabled (`--mm:./bench/counted.nim`). The counters can affect
timings. Use `study.sh memory` for stock release timings and separate
allocation counts. Use an idle Linux x86-64 machine with the
[pinned Nimony compiler](../../docs/compiler.md).

## Check a build

The [study driver](study.nim) exports committed sources from Sersir and
sibling [JSON](https://github.com/gabbhack/sersir_json) and
[MessagePack](https://github.com/gabbhack/sersir_msgpack) checkouts.
Each defaults to `HEAD`. Set `NIMONY` to the absolute path of the pinned
executable. Install Git, GCC, GNU coreutils, findutils, tar and the Nimony
`validator`. From the Sersir root, use Bash and a fresh output directory.

```bash
b=bench/compile
mkdir -p "$b/out"
out=$(mktemp -d "$b/out/run.XXXXXXXX")
"$b/study.sh" test
"$b/study.sh" run project "$out/project" --cases json mp both test-json test-mp --backends check --reps 1
"$b/study.sh" summary "$out/project" --cols new_out need defer binding stdops
```

`test` checks the driver with synthetic data. `check` verifies compilation.
Use `--backends c n` to build and execute the clients. The driver saves
the revisions, compiler and flags in `meta.json`, samples in `raw.csv`
and compiler output under `logs/`.

## Compare revisions

On a branch based on `origin/main`, compare that base with the committed
changes. Both sides use the same adapters unless you also set
`--base-json-ref` and `--base-msgpack-ref` with `--base-ref`.
Use `--core-ref`, `--json-ref` and `--msgpack-ref` to replay specific commits.

```bash
"$b/study.sh" run project "$out/build" --paired --base-ref origin/main --cases plain both --reps 3
"$b/study.sh" compare "$out/build/before" "$out/build/after"
"$b/study.sh" runtime "$out/runtime" --base-ref origin/main --fixtures core traversal --reps 3
"$b/study.sh" compare "$out/runtime"
```

The build comparison alternates independent builds. The runtime command
compiles once per revision, backend and fixture, then alternates executions.
The driver copies its current `bench/measure.nim` into both temporary
exports, including the selected adapter benchmarks. It records the timer's
hash in `meta.json` and rejects differences in fixture or counter sources.

The report shows each revision's median and median absolute deviation (MAD).
For runtime and paired builds, `change` is the median of
`after[rep] / before[rep] - 1` across matching repetitions, expressed as a
percentage. Independent builds use the ratio of the two medians. A zero
denominator makes the change undefined (`-`). Keep input checksums,
operation counts and allocation counts equal. Use `--compare-allocations`
when measuring a change in allocations.

## Select a workload

| Command | Measures |
| --- | --- |
| `run project` | [Order page](domain.nim), imports and adapter test clients |
| `run cold` | Builds with empty project and standard library caches |
| `run probe` | Cost of a host plugin or a separate transport module |
| `run scale` | [Generated models](cases.nim) with varying width, depth and number of calls |
| `variants` | Constructor counts, output sizes and compile time for inline and flattened cases |
| `runtime` | [Codec fixtures](runtime.nim) on C and native |
| `memory` | Per-manager compilation, cleanup, allocations and peak resident memory |

For a small variant build and a memory manager check, run the following.

```bash
"$b/study.sh" variants "$out/variants" --models 0+0 1+1 0+2 --backends check --reps 1
"$b/study.sh" memory "$out/memory" --managers arc --backends c --check-only
```

In `1+1`, one selector lives in the root record and one in a flattened
child. The memory check builds each configuration and validates successful
reads, failures and cleanup. Omit `--check-only` to collect samples, then
run `"$b/study.sh" memory-report "$out/memory"`. A paired memory run uses
`--paired --base-core-ref origin/main`. Add `--layouts` to measure the
same data with transparent wrappers and flattened fields.

## Cache protocol

Each suite has a private cache. Except for `cold`, the driver primes the
standard library and host tools before timing.

- `clean` builds the project from scratch. `noop` rebuilds unchanged sources.
  `client` edits a trailing literal. `schema` adds a field to `Page[T]`.
- `first` starts from an import-only snapshot. `hit` keeps all cached
  plugin replies. `miss` removes the replies added at first use.
  Compare `hit` with `miss` to isolate the work of the plugin.
- For `flat16` the driver also removes just the flag or body replies.
  On `check` it can remove only `needtypes` replies.

Keep raw samples, logs and generated files under the ignored `out/`
directory. Record the full revisions and command with any published result.
