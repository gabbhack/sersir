# Sersir 0.3a · build cost

**Clean builds pay for the plugin. Edits pay for the codecs in the changed
module.** For an order page with six models and both formats, Sersir added
**1.58 s native / 1.96 s C** to a clean project build, **303 / 732 ms** to
a client edit and **9 / 10 ms** to a no-op.
Baseline: the same models without serialization, not hand-written codecs.
Deltas compare medians.

[Reproduce](../bench/compile/README.md) · [Samples](../bench/compile/results) ·
[Nimony limits and reproducers](../bench/compile/nimony)

## Consumer builds

Wall ms, **native / C**, default flags, warm stdlib. Start with an empty
project cache. Rebuild unchanged, edit a client literal, then add a field in
the model module. Run binaries outside the timer.

| Order page | Clean | No change | Client edit | Schema edit |
|---|---:|---:|---:|---:|
| Plain types | 86 / 238 | 11 / 11 | 54 / 85 | 78 / 92 |
| + `sersir/core` only | 112 / 275 | 13 / 13 | 57 / 86 | 81 / 100 |
| Public API + markers, no calls | 1,249 / 1,427 | 17 / 18 | 67 / 95 | 86 / 110 |
| Both adapters imported, no calls | 1,332 / 1,556 | 21 / 21 | 70 / 104 | 97 / 121 |
| JSON round trip | 1,520 / 1,873 | 19 / 20 | 254 / 531 | 285 / 591 |
| MessagePack round trip | 1,530 / 1,861 | 20 / 20 | 242 / 514 | 277 / 544 |
| Both round trips | 1,663 / 2,202 | 20 / 22 | 357 / 816 | 394 / 878 |

- **Startup.** Even unused plugin declarations trigger a host build. With
  both formats, validation and compilation took 1,114 / 1,115 ms. Empty
  **both** caches and that rises to 5,080 / 5,090 ms; total wall time
  6,276 / 6,854 ms vs 382 / 527 plain.
- **Edits.** No-op: zero nifmake jobs. Client: no new plugin outputs, yet
  one `cc` job cost 544 of 816 ms. Schema: six new outputs, two `nimsem`
  jobs, 31 translations, six C compilations. Broad invalidation also occurs
  without Sersir.
- **Second adapter.** JSON, MessagePack and both each produced 12 body files
  (36,725 bytes). Nimony specializes them per adapter: main semantic NIF grew
  from 365 to 541 kB adding MessagePack to JSON. Actual `tmodels` suites:
  1,940 / 2,709 ms JSON, 1,656 / 2,119 MessagePack. Different tests, not a
  format ranking.

## Scaling

First use after an import-only build. JSON read + write, one module, native ms.

| Total int fields | 16 | 64 | 128 | 256 |
|---|---:|---:|---:|---:|
| `flat` (4, 16, 32, 64 types) | 238 | 601 | 1,113 | 2,119 |
| `wide` (one type) | 175 | 263 | 402 | 707 |

- Roughly **31 ms per extra type** vs **2.2 ms per extra field** over
  these ranges. One type at 1 / 32 call sites: 155 / 161 ms. Declaring 64
  types without calls: 69 ms plain, 87 marked. A nested chain of 4 / 8 / 16
  types took 235 / 336 / 571 ms. Do not extrapolate beyond the depth guard.
- At 16 types: write 317 ms, read 372, both 601. MessagePack 601; both
  formats 897. One alias per field: 612. Omit predicate + default per field:
  729, including 64 extra binding outputs. Explicit `deriveSerde` per type:
  707; batched: 665. Neither beat markers.
- **Exception: independent selectors.** Reading 2 / 4 / 6 / 8 boolean
  `case` blocks took 134 / 167 / 364 / 1,510 ms. `construct` in
  [generate.nim](../src/sersir/plugin/generate.nim) emits a constructor per
  reachable combination. From 6 to 8, semantic NIF grew 0.79 → 4.48 MB;
  a plugin cache hit still cost 1,484 ms at 8. This is emitted code growth,
  not extra plugin launches.

## Where the time goes

**Many types: plugin round trips.** [Marker concepts](../src/sersir/derive.nim)
request two flags and two bodies per flat type. Each starts with a declaration
request: eight [plugin](../src/sersir/plugin/derivecodec.nim) answers per type.
Native edits with 16 types, same live code:

| Answers evicted | None | Flags | Bodies | All 128 |
|---|---:|---:|---:|---:|
| Wall ms | 373 | 462 | 483 | 573 |
| `nimsem` ms | 132 | 221 | 244 | 335 |

Flags and bodies include declaration requests. Evicting only the 64
`needtypes` answers raised `check` from 147 to 244 ms. At 64 types, full
replay added 811 ms to a 1,257 ms cached native edit. These controlled
misses measure replay cost, not potential savings on every edit.

**Wide readers: GCC.** First use on C reverses the native ranking: 3,687 ms
for 128 fields vs 1,989 for 32 small types. With cached answers:

| C client edit (ms) | 16 fields | 64 | 128 | Read 128 only | Write 128 only |
|---|---:|---:|---:|---:|---:|
| Default `-O1` | 233 | 985 | 3,564 | 3,221 | 467 |
| `--opt:none` | 173 | 321 | 558 | 284 | 378 |

One GCC job took 3,287 of 3,564 ms. [Replaying identical C](../bench/compile/results/width-c/gcc.txt)
without tree dead-store elimination cut reader compilation from 3,066 to
2,046 ms. Writer: 285 → 286 ms despite twice the source bytes. This isolates
compiler work, not a proven source fix.

## 0.3b priorities · proposals only

1. **Publish the build recipe first.** Retain matching project and stdlib
   caches. Put frequently used codecs behind a non-generic procedure in a
   stable module. Moving that procedure out of the edited file cut client
   builds from **373 / 824 to 120 / 113 ms**. Clean and schema builds stayed
   similar. For local iteration, compare native or `--opt:none`; do not
   change release defaults on compile data alone.
2. **Target wide readers, not adapter parsers.** Prototype smaller dispatch
   and slot-handling functions. Measure `wide64`, `wideread128`, `choices8`
   and the order page. Keep duplicate, missing, inactive-field and path semantics,
   ownership and runtime speed. For independent cases, test sharing checks
   across constructor leaves. Do not silently change wire layouts.
3. **Reduce startup and request count with Nimony.** Seek validated plugin
   reuse across clean projects and opt-in initial type delivery. Benchmark
   `pluginbuild` and `flat64` separately. A tiny native host plugin built in
   220 ms; adding `parseStmt` raised it to 456 vs 1,118 for Sersir. This
   synthetic contrast does **not** justify rewriting the generator or adding
   another cache. Preserve registration, visibility and diagnostics.

## Scope

Merged 0.2, Nimony `e5cbbd77`, Linux amd64, Ryzen 7 8845H, GCC 16.2.1, four
build jobs. 1,235 timed invocations. Medians of five, three for cold and C
scaling. Clean dual-format median absolute deviations: 6.5 / 3.1 ms. Profile
jobs overlap. One machine, warm OS caches, small samples, synthetic extremes;
no release, throughput or cross-platform claims. Independent regression suite:
186/186 passed. No production changes.
