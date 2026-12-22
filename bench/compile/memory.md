# Result baseline · 0.4a.3

This measures the cost of a **checked, complete operation** on one thread,
not parser instructions in isolation. No cycles, threads, streaming, LLVM or
changes to Protocol 1. Compare strategies **within** a backend and fixture.

## Replay

Use the [compile harness prerequisites](README.md#compare-revisions), Linux
`/proc`, `taskset` (if pinning) and an unmodified Nimony built with `hastur
build all`. Fetch these commits; the working trees need not be at the pins:

| Repository | Default commit |
|---|---|
| `gabbhack/sersir` | `972511a900d7f5092fea60a1cdc347bbaf87feb9` |
| `gabbhack/sersir_json` | `5dc1052f543586705effe423c3c81c330cb0109f` |
| `gabbhack/sersir_msgpack` | `2f02d9348dd05acfc8532ee6f59508fdf33bdc64` |
| `nim-lang/nimony` | `e5cbbd7794d574cfa4be22057ba1f9c851d80b74` |

From the harness checkout, not a checkout of the older library:

```bash
# If needed: source tools/nimony.sh pinned
b=bench/compile
python3 "$b/test_memory.py"
# Optional: run only the correctness gate on a subset. Use fresh output names.
python3 "$b/memory.py" "$b/out/check" --backends n --managers arc yrc --check-only
# Reference run. Replace 8 with an available logical CPU, or omit --cpu.
python3 "$b/memory.py" "$b/out/result" --cpu 8 --setup-jobs 3 --jobs 4 \
  --ops 100000 --build-reps 3 --reps 5 --seed 403
python3 "$b/memory_report.py" "$b/out/result" > "$b/out/tables.md"
```

Defaults cover `c n` × `atomicArc arc orc yrc`. `--setup-jobs` overlaps only
untimed setup. Use an idle host. Run the package suites separately before
collecting a baseline; the review archive includes their exact wrapper and
logs. Do not mix in legacy `runtime.py` samples: those time instrumented
builds, use other pins and report different units of work.

To compare two **complete** revision sets, pass `--paired`. Both sets default
to the table above. Override either or both with `--[base-]core-ref`,
`--[base-]json-ref` and `--[base-]msgpack-ref`. For example, an A/A control
(CI-only differences) using shorter batches:

```bash
python3 "$b/memory.py" "$b/out/paired" --paired \
  --base-core-ref 129a500 --base-json-ref 29bfb01 --base-msgpack-ref 24eaf24 \
  --backends n --managers arc --setup-jobs 3 --cpu 8 --ops 1000 --reps 2 --build-reps 1
python3 "$b/memory_report.py" "$b/out/paired"
```

Each side uses the same harness files, not its own benchmark code. Pairs
are adjacent within each backend/strategy/case (whole phase sequence for
builds), before first on odd trials, after first on even trials. The table
reports median and full range of the **paired differences**, not the
difference of two medians. A single-revision run gives absolute values side
by side. This runner expects `Result` on both sides: for an incompatible
future API, adapt the call boundary separately, keeping oracles, operation
counts and the original checkout for replay.

## Evidence gates

- Export committed `src` and `tests` with Git. Partition project, standard
  library and `XDG_CACHE_HOME` by side, backend, strategy and mode. Retain
  Nimony's native allocator. Every compile emits a fresh dependency list;
  require exactly the selected stock strategy and, only for counted builds,
  the wrapper. Every executable identifies its backend, `gc*` define and
  mode, including no-op builds. The host plugin isn't the consumer under test.
- Build **all** selected debug, stock `-d:release` and counted release apps
  and run `check` before sampling. Nonzero exits, wrong output, unexpected
  phase jobs or residual occupied heap abort the run. `memory_report.py`
  checks preflight transcripts, coverage, repetition IDs, operation counts,
  checksums and separation of metrics; it rejects incomplete runs.
- [Fixtures](mm/fixtures.nim): `core` uses the in-tree Packed test adapter;
  `json` and `mp` use the actual packages. `value` and `flat` read the same
  two fields as a value and a ref; `write` encodes that ref. `tree` reads
  a recursive ref model with two children, sequences and 96-byte labels;
  `encode` writes it. `fail` rejects the second child's final field with
  the expected kind and `/kids/1/ok`. Compare all bytes against independently
  constructed wires, and all fields, lengths, error kinds and paths against
  constants. These checks and the checksum run **inside** each operation.
- `owned`/`borrowed` read 40 bytes (Packed), two strings of 96 and 40 bytes
  (JSON) or a 96-byte text and 40-byte binary (MessagePack). JSON also has
  `retained`. Check lengths, contents and actual addresses against the
  input ranges, including non-aliasing for owned results. Keep inputs live;
  JSON uses unescaped data. Payload sharing need not mean zero allocations.
- [Cleanup](mm/lifetime.nim) is independent of allocator counters. Count two
  leases by ID on success, bad `/ok` after both acquisitions and trailing
  input after construction. Record releases before and after the strategy's
  drain at 1 and 8,192 messages per path. Types can contain cycles but the
  values never do. `GC_fullCollect()` for `orc`/`yrc` is **outside** batches.
  Check occupied bytes against the post-warm-up starting point after the
  drain. The pre-drain delta can include collector state, not just live data.

## Samples

- Compile the shared `project('both')` consumer (`Page[Order]`, both adapters)
  in stock release, `--profile --report --parallelBuild:4`. Time the compiler
  invocation only, not edits, cache copying, program execution or parsing.
  `clean` removes the project cache, not stdlib or OS caches. Then `noop`
  writes nothing, `client` changes a trailing sentinel, `schema` adds a field
  to `Page`. `first` restores a separate import/model-only snapshot and adds
  the first codec calls. Execute each product and check sentinel, wire sizes
  and decoded data. These are end-to-end costs, not isolated codegen times.
- Shuffle configuration blocks per repetition from the recorded seed. Run
  measured processes **serially**. For each case, a fresh process performs
  one check and 1,024 warm-up operations, drains, then runs one uninterrupted
  batch. `--ops` sets its size; multiply by ten for `value`, `flat`, `write`
  and both Packed ownership paths. No per-iteration clocks or forced GC.
  Stock `ns/op` includes automatic reclamation, not a final forced drain.
- Stock `peak KiB` is Linux `VmHWM` read inside that process after draining;
  it includes startup, code, fixtures, warm-up, batch, collection and I/O up
  to the read. It is neither per-operation heap size nor compiler RSS.
- Separate `-d:release -d:nimTypeNames` processes use `--mm:./counter/NAME.nim`.
  The basename preserves `gcName`; the file includes `std/system/NAME` and
  exposes `getMemCounters(allocator)[0]`. Check the counter with an allocating
  flat ref. `alloc/op` is the difference across the same batch divided by its
  length, including allocator calls by automatic collections. No bytes, frees
  or timings are inferred from it. Never substitute `bench/counted.nim`.

Keep the entire run (`meta.json`, `raw.csv`, `logs/` with commands, profiles,
strategy dependencies and checks) under ignored `bench/compile/out/` and
[archive externally](../../CONTRIBUTING.md#research-artifacts) with the
harness commit, tool versions, replay command and SHA-256. Do not commit raw
or generated results. A range describes the repetitions, not a confidence
interval; compare the no-ref control before attributing differences to ref
counting. Nothing here tests thread safety or cyclic data.
