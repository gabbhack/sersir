# Protocol 2 vs 0.4a.3 · complete messages

**No allocation change in 1,000 pairs.** Median paired latency changed by
−0.1% on C and +0.4% on native across 100 cells each. This is not a uniform
speedup. The clearest costs were borrowed JSON on C and tiny writes on
native. Use the measurements below for the specific backend and manager.

[Raw evidence and analysis](https://gist.github.com/gabbhack/a1befc130708a909cf522db8866ef586/a016b8429a2c35802aeda1a1d0ad5097a631476c)
· [Workloads and gates](memory.md) · [Protocol 2](../../docs/design.md#compatibility-boundary)

## Design

Linux x86-64, Ryzen 7 8845H, Nimony `e5cbbd77`, GCC 16.2.1, 2026-12-22.
The [0.4a.3 pins](memory.md#replay) and the three revisions below were built
from clean exports in the **same run**, not compared to historical timings.
The primary study predates the adapter boundary fixes. Its measurements and
revision pins are unchanged. A [follow-up](https://gist.github.com/gabbhack/23a25bef14f0dd36c5a29fdbc21f0162/4ae7ad25725cc896743a87a77bf6a40780212fd6)
verified unchanged allocation counts across 200 pairs and byte-identical
release executables before and after the fixes for the targeted message and
streaming workloads.

In the primary study, only complete calls differ:
`case` on `Result` vs `try` with an owned diagnostic on failure. The harness
retains independent expected wires, decoded fields, path/kind/message checks,
address comparisons, checksums and resource counts. No re-encoding oracle.

All 48 debug, release and separately counted builds passed before timing.
Each backend × manager × fixture cell has five stock and five counted pairs.
Runtime processes used logical CPU 8. Pair order alternated by repetition;
cell order was shuffled. Three build pairs used four jobs. Other activity
on this host was not excluded. These are local observations, not confidence
bounds. No streaming, cycles, LLVM or multi-threaded runtime claims.

## Stock results

For each cell take the median of `100 × (after / before − 1)` by repetition.
Positive means slower. Columns show the median across 25 fixtures, their
range, counts at least 5% slower and the range of paired median peak RSS
changes (KiB). RSS covers the whole process, not just live model storage.

| Backend | Manager | Latency | Range | ≥5% slower | Δ high water |
|---|---|---:|---:|---:|---:|
| C | atomicArc | +0.2% | −3.7…+7.4% | 2 | −24…+12 |
| C | arc | +0.1% | −8.1…+2.1% | 0 | −28…+16 |
| C | orc | −0.4% | −9.6…+7.7% | 1 | −24…+40 |
| C | yrc | −0.7% | −3.1…+7.3% | 1 | −36…+12 |
| Native | atomicArc | +0.4% | −6.9…+11.3% | 5 | −8…0 |
| Native | arc | +0.9% | −9.0…+9.5% | 2 | −8…−8 |
| Native | orc | +0.7% | −8.2…+9.3% | 5 | −12…−4 |
| Native | yrc | −0.2% | −8.9…+6.7% | 2 | −8…0 |

170 cells stayed within 5%, 12 improved by at least 5%, 18 regressed by at
least 5%. Among 24 nested failure cells only native orc MessagePack crossed
that threshold (+5.8%); fresh builds gave −0.5% and −1.7%.

Counters used the matching collector, outside latency runs. Core and
MessagePack borrowed reads stayed at zero allocations; JSON borrowed reads
stayed at two despite aliasing both spans. Owned equivalents used one, two
and four respectively. Median pending-byte deltas were zero. Residual bytes
were zero after collection. Both field and finalization failures released
all acquired resources (deferred collection allowed for yrc).

Build change, median of 12 paired ratios per column (four managers × three
repetitions); no individual manager/phase median regressed by 5%.

| Backend | Clean | No-op | Client | Schema | First consumer |
|---|---:|---:|---:|---:|---:|
| C | −0.6% | +0.1% | +0.4% | −1.2% | −1.7% |
| Native | −0.9% | −3.8% | −3.9% | −1.2% | −1.8% |

## Regression investigation

For every ≥5% slowdown and four controls, run **seven new pairs** on fresh
builds and again reversing only fixture registration. For nine cells also
vary inlining of the **test validators**, not the library. Keep all checks.
These 616 + 252 rows are separate from the stock results. See `analysis.txt`
for all cells tested and `stock/` for the original generated call sites.

- **C borrowed JSON:** atomicArc, orc and yrc went from 213–216 to 229–232
  ns/op (+7.3…7.7%); arc improved 8.1%. All four directions reproduced in
  both fresh builds. Stock `jsonBorrowed` has a `checkWords` call on the
  three slower new builds but not the old ones; arc shows the opposite.
  Forcing validator inlining removed the calls and gave −6.5…−15.9% on
  those three. With inlining forbidden, atomicArc and orc stayed slower,
  yrc did not. The checked consumer is sensitive to code generation; this
  does **not** isolate a parser cost or justify changing borrowing.
- **Native tiny core writes:** arc went from 22.4 to 25.5 ns/op (+9.5%
  paired), atomicArc +6.2%, yrc +6.7%. All three repeated in both fresh
  builds. With inlined validators atomicArc and yrc changed sign, but arc
  remained +19.7%. Both sides still allocate once and compare all bytes.
  The arc cost remains unresolved; do not assume direct returns are free.
- **Other native outliers:** atomicArc owned JSON (+11.3%) and orc core
  encoding (+9.3%) repeated at +7.9% and +10.6%, then reversed to −2.7%
  and −9.9% with registration order changed. orc borrowed MessagePack
  stayed +5…6% across orders but reversed in both validator controls.
  No evidence of extra copies or retained resources. No layout tuning was
  applied to the library or the reported stock run.

## Replay

From the current core root, verify the historical archive and recompute its
paired tables with the current driver. The archive README describes the
separate follow-up and oracle checks bundled with the original study.

```bash
driver=$PWD/bench/compile/study.sh
git clone https://gist.github.com/a1befc130708a909cf522db8866ef586.git raw-04b
cd raw-04b
git checkout --detach a016b8429a2c35802aeda1a1d0ad5097a631476c
cat paired-04b.tar.xz.b64.* | base64 -d > paired-04b.tar.xz
echo 'bdb4ae6b472db285dae0ceebff137c413a0c9922b5c047c6520b04701b1b7b66  paired-04b.tar.xz' | sha256sum -c -
tar -xf paired-04b.tar.xz
cd evidence
sha256sum -c SHA256SUMS > /dev/null
"$driver" memory-report paired | diff -u paired/tables.md -
```

For live replication use a current core checkout containing `cb08413` with both
adapter repositories as siblings and their feature commits fetched. Follow
[setup](memory.md#replay) and use a new output directory. `paired/meta.json`
records tool and source hashes. The archive README covers the two controls.

```bash
b=bench/compile
"$b/study.sh" memory "$b/out/paired" --paired \
  --core-ref cb084130c3db8a27eb86e0f09f0450617038655d \
  --json-ref 2fcee4c6a6cab841845dd3ecba16c594afe17c0c \
  --msgpack-ref 6a46daaac323ad858104e57c54c239fbca3ccc19 \
  --cpu 8 --setup-jobs 4 --jobs 4 --ops 100000 --build-reps 3 --reps 5 --seed 403
"$b/study.sh" memory-report "$b/out/paired"
```
