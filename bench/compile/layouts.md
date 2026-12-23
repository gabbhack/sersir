# Transparent and flat layouts · 0.4c

[Primary measurements and offline replay](https://gist.github.com/gabbhack/0a850ec9e385d1e0e987dd464c2711e5/14b3c686554ecc670ab08f808a916ca043bc07d9) · tar.xz SHA-256:
`099016d6f5c8b64e6a046a65cb4dc9b44fb085ccd4f6eedcf5aeaba57a90d854`.

Linux x86-64, Ryzen 7 8845H, Nimony `e5cbbd77`. C and native, no LLVM.
The host was shared and busy. Keep the paired ranges in the archive in mind.

## Primary comparison · core `1b7fa34`

- **Ordinary:** merged 0.4b → `1b7fa34`, same manually flat source.
  All eight stock release runtime executables and all eight clean consumers
  matched byte for byte. Timing differences here measure noise, not faster code.
- **Projected:** manual → equivalent annotated models at `1b7fa34`. `value` flattens
  the ID; `flat` adds a transparent ID; recursive nodes and MessagePack packets
  compose both. All use the same independent Packed, JSON and MessagePack
  bytes. The compile workload instead splits `Customer` in the Order project.
- Both comparisons use atomicArc, arc, orc and yrc. Each cell reports the
  median **paired** percentage change; tables summarize cells by median.
  Positive means more time. Stock release for timing, separate counters for
  allocations. See [the harness](memory.md) for phase and collection rules.

## Runtime

**No allocation changes** across 1,200 matched triplets. All samples returned
to the heap baseline after collection. Borrowed core and MessagePack reads
allocated nothing. JSON `seq[TextSpan]` still allocated twice per operation;
input address checks confirmed zero-copy payloads, not zero storage.

Six repetitions × 25 cases per manager. Median paired latency change:

| Backend / comparison | atomicArc | arc | orc | yrc | All 100 cells |
|---|---:|---:|---:|---:|---:|
| C / ordinary | −0.5% | −0.5% | +0.7% | −0.1% | −0.1% |
| C / projected | +1.0% | +1.1% | +1.9% | +0.8% | +1.0% |
| Native / ordinary | −1.2% | +0.6% | −0.5% | +0.2% | −0.5% |
| Native / projected | +0.2% | 0.0% | −0.5% | +1.4% | +0.2% |

These suite medians include unchanged controls: core buffers and JSON text
sequences use no annotated fields. MessagePack packets do. Longer runs in
all six execution orders covered every projected slowdown ≥10% plus fixed
atomicArc controls. Nine of ten fell below 10%. The exception was native
yrc retained JSON (+16.0% median paired elapsed time). In eight rotating
blocks, changing **only an unrelated MessagePack packet** from manual
to combined layout slowed that same `seq[TextView]` read by 12.5% or
13.5%, depending on the other models.
The full endpoints reproduced +15.8% (345 vs 402 ns). This is consistent
with executable layout sensitivity, not extra work in the JSON reader.
The exact machine-level cause is unresolved.

## Compilation and size

Three repetitions, four jobs. Wall-time changes below are medians across
managers; `[min, max]` is the range of their paired medians for clean builds.

| Backend / comparison | Clean | No-op | Client | Schema | First use |
|---|---:|---:|---:|---:|---:|
| C / ordinary | +4.4% [−18, +19] | +3.2% | +1.3% | −0.4% | −1.1% |
| C / projected | +1.2% [−28, +14] | −4.4% | +2.0% | +2.6% | −2.6% |
| Native / ordinary | +4.2% [+1, +6] | +11.3% | −0.5% | −0.4% | −2.0% |
| Native / projected | +1.4% [−3, +8] | +2.7% | +6.8% | +3.0% | +12.0% |

The native no-op ran no jobs (~25 ms). Native first use was the clearest cost:
+4–20% across managers. Profiles showed more semantic work (+19%) and
backend work (+12%). Order requests rose 46 → 55
and generated codec bodies 71,985 → 73,772 NIF bytes (+2.5%; 0.4b: 72,265).
The smaller runtime models repeat many specializations: 41 → 119 requests,
64,117 → 74,990 body bytes (+17%). These counts include plugin metadata,
not machine code. Release executables grew 0.2–2.0% for Order, 0.5–1.9%
for the runtime harness. This is a compilation and size trade-off, not free
abstraction.

## Review checks · not new timing estimates

The primary measurements predate the invalid-storage diagnostics. An
**earlier validation set** (core `b99f7aa`, JSON `3384f93`, MessagePack
`334c74f`) matched all 16 ordinary and projected runtime binaries.

All three runtime rechecks ran one build and one repetition per cell on the same
backends and memory managers. All 200 allocation triplets matched all six
primary repetitions. The 72 check logs and 48 release executable hashes
also matched. Revisions below are core / JSON / MessagePack.

**[First review](https://gist.github.com/gabbhack/3a1f82c1d70a5d2beaf296b4e892504d/3aaebec02b56ab28fd1e96ae5e94267522f5c063)**
(`1ff8e97` / `c4326c2` / `3132d09`). The annotated runtime harness added
seven declaration requests: **119 → 126**, +816 bytes of plugin metadata.
To check for forwarding through `Opt`, the generator requested `seq` three
times for `Leases`, and `string` three times and `Span` once for `Box`.
Body sizes and Order requests stayed unchanged. In a separate C/arc rebuild,
only nine source locations differed in the decoded NIF bodies: an import
shifted `ref` by one line. Archive SHA-256:
`1a0b484e6d5d704493920675afb7db015b5e81ba7fed4d64ee87b773fdd5ef8d`.

**[Reader-bound framing](https://gist.github.com/gabbhack/e6c5b4a8cdf6d201e81ddcb914074e3e/10e7f6367dee8dc1f6a2d2f527a37363bd3065c7)**
(`ba1b96f` / `15d0215` / `d6fe0ff`). No further requests or size changes.
All 36 C/arc runtime codec bodies matched the first review byte for byte.
The main harness has no recursive transparent option, so a separate probe
compared `55f1c13` without a collision to `ba1b96f` with one. All 104
allocation counts matched (six readers × null and non-null, plus Packed,
across eight configurations). No heap remained above baseline after
collection. Archive SHA-256:
`aa72cae08aada27cb89079851da850978c398c53ea1a5f468b0015b68db6925a`.

**[Reference bases and aliases](https://gist.github.com/gabbhack/055272d044960e051d859d5c7ecf82ae/3bc5c6c36399641b9be39b1b2ffe7cb3b57a93b2)**
(`a84b1ac` / `16a5479` / `2994b81`). The main harness uses markers. Its
requests and sizes match reader-bound framing. Separately, a recursive
option with a `ref object` base matched all 104 allocation counts for the
working non-inherited chain at `c5aef13`. No residual heap after collection.
Archive SHA-256:
`f2164a6952ab8bf79306fca8c445d733779a30ceae10ae1d02073d62cb6c335d`.

## Explicit registration · `c5aef13` → `a84b1ac`

A syntax pass preserves the generic ref alias name before type resolution.
It adds one plugin reply per `derive*` call, **not** per model. With 16 flat
JSON records, one call adds 513 bytes of replies vs 4,070 for separate calls.
Neither adds declaration requests. Binary NIF bodies grew by 4 and 31 bytes,
respectively. All 96 decoded bodies from C builds matched after accounting
for temporary symbol numbers and index offsets.

First use with warm imports and plugin, median paired wall time change
[min, max]. Six pairs per backend (four jobs), then ten pairs of `check`
only (one job on one logical CPU). The control also varied widely on the
shared host; negative values are not evidence of a speedup.

| Registration | C | Native | Check only |
|---|---:|---:|---:|
| Markers | −12.4% [−32.8, +16.9] | −3.3% [−9.8, +8.9] | −2.4% [−59.8, +35.0] |
| One call | −5.3% [−23.3, +42.4] | −12.4% [−28.9, +23.5] | −4.5% [−38.7, +34.9] |
| 16 calls | +0.6% [−19.9, +17.3] | −7.0% [−37.6, +39.0] | −5.2% [−37.9, +60.4] |

Each archive includes exact revisions, commands and an offline replay.

## Reproduce the primary measurements

Fetch both sibling repositories and put the pinned compiler on PATH.
Use a fresh output directory and an available CPU.

```sh
j=7bf3a420a23932ee82590f2f0e1b28e69566c408
m=d992d3838028b08f772befb4d5f20206d719f11c
out=bench/compile/out/layouts
python3 bench/compile/memory.py "$out" --paired --layouts \
  --base-core-ref 1db6c1e01a6c7e75b1b566d41ea4f648a4c6364c \
  --core-ref 1b7fa342a5dd1d7e6510c96a09c8a25e0aa3f7c6 \
  --base-json-ref "$j" --json-ref "$j" --base-msgpack-ref "$m" --msgpack-ref "$m" \
  --jobs 4 --setup-jobs 4 --cpu 8 --seed 404 --ops 30000 --reps 6 --build-reps 3
python3 bench/compile/memory_report.py "$out"
```
