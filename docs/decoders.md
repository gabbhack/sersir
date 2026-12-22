# Sersir 0.3b · generated decoders

[Baseline](compile-time.md) · [Reproduce](../bench/compile/README.md#compare-decoders-03b) · [Samples](../bench/compile/decoder-results)

The large gains come from **less work after expansion**, not faster plugin
calls. A 128-int JSON reader took 473 ms instead of 4,373 ms on C. Eight
independent boolean selectors took 564 ms instead of 13,220 ms. Small
records still use the original decoder. Clean projects pay more to build
the larger host plugin.

## Build time

Merged 0.2 (`8a346ae`) → `11b7eca`. Same adapters, Nimony `e5cbbd77`,
GCC 16.2.1, Linux amd64, Ryzen 7 8845H, four build jobs. Default compiler
settings (GCC `-O1`); no reduced checks. Median wall ms, three repetitions
per revision and backend, no trimming. `first` adds a consumer to cached
imports including the plugin. `hit` edits the consumer with all plugin
answers retained. Neither is a clean project build.

| JSON model | C first | Native first | C hit | Native hit |
|---|---:|---:|---:|---:|
| 16 ints, both directions | 475 → 493 | 227 → 217 | 275 → 264 | 159 → 153 |
| 64 ints, both | 1,347 → 583 | 312 → 283 | 1,287 → 432 | 269 → 235 |
| 128 ints, both | 4,674 → 942 | 506 → 401 | 4,833 → 819 | 432 → 343 |
| 128 ints, read | 4,373 → 473 | 280 → 210 | 4,020 → 261 | 214 → 133 |
| 64 mixed fields, read | 976 → 527 | 272 → 222 | 834 → 317 | 229 → 166 |
| 2 selectors, read | 418 → 433 | 162 → 165 | 186 → 186 | 125 → 116 |
| 4 selectors, read | 459 → 455 | 205 → 189 | 345 → 202 | 150 → 123 |
| 6 selectors, read | 2,150 → 496 | 429 → 201 | 2,217 → 269 | 384 → 150 |
| 8 selectors, read | 13,220 → 564 | 1,859 → 293 | 13,146 → 442 | 1,768 → 239 |

For the 128-int and eight-selector readers, respectively, first use still
writes four plugin answers each. A hit writes none. On a hit, GCC time fell
from 3,828 to 144 ms and from 12,111 to 256 ms. The improvements survive
caching. These are compiler phase timings, not extra time to add to wall.

The plugin response and the compiler's expanded module shrink by different
amounts. Bytes on first use (reader only, same counts on C and native):

| Model | Plugin body | Main semantic NIF | Semantic change |
|---|---:|---:|---:|
| 128 ints | 82,995 → 31,370 | 166,704 → 77,520 | −53.5% |
| 2 selectors | 7,620 → 7,620 | 50,616 → 50,616 | 0% |
| 4 selectors | 17,774 → 16,687 | 152,188 → 73,442 | −51.7% |
| 6 selectors | 56,885 → 37,445 | 790,854 → 135,803 | −82.8% |
| 8 selectors | 238,079 → 118,881 | 4,484,169 → 431,978 | −90.4% |

## What changed

[Generator](../src/sersir/plugin/generate.nim) · [Slot operations](../src/sersir/layout.nim)

**Wide records.** Starting at 16 fields, finish defaults before one ordered
presence check. Report the first missing key with its original path. Move
values into the total constructor through non-raising, branch-checked slot
operations. An absent `Opt` remains distinct from a supplied `none`.
Previously every constructor argument could exit with `SerdeFailure`.

Group eight or more identical plain numeric or boolean fields into a fixed
array of typed slots. Share one read and duplicate check per group. The
existing key lookup still resolves aliases and preserves the actual wire
spelling on errors. A constant offset table handles interleaved groups;
a uniform record needs neither that table nor a separate presence array.
Managed fields, distinct types and custom readers keep individual slots.
No pointer casts, uninitialized payloads or changes to Protocol 1.

**Independent selectors.** At eight or more combinations across at least two
independent `case` sections, select tags once. Check inactive inputs and
run active defaults in declaration order. Validate required active fields
before construction. Bind plain scalars once; move managed payloads only in
the chosen constructor. Keep the positional tag prefix and `untagged`
evidence rules. No live discriminator changes.

The constructor count is **still a product**. For eight boolean selectors
there are still 256 leaves. The leaves no longer repeat validation, fallback
expressions or raising field extraction. A tag-only constructor with runtime
selectors would expand again in [Nimony](../bench/compile/nimony/README.md#runtime-selectors-still-produce-a-constructor-product)
and can call client defaults even for supplied values. A linear general
solution needs a safe way to initialize independent sections separately.

Both optimizations retain the original path for ignored payloads or fields
more than one ancestor away, preserving default and error order. Nested
selectors retain recursive selection. Thresholds are generator heuristics,
not model limits. Writers, registration, binding and the plugin protocol
are unchanged.

## Controls and cost

The main runs measured one revision at a time. A separate six-pair control
alternated which revision ran first, with independent caches. First-use
medians in ms (do not pool these with the three-run series):

| Model | C | Native |
|---|---:|---:|
| One four-int record | 470 → 469 | 196 → 192 |
| Sixteen four-int records | 1,419 → 1,395 | 745 → 764 |
| One 16-int record | 520 → 498 | 226 → 213 |
| Two selectors | 421 → 452 | 169 → 176 |

For the four-field controls, first use varied by −2.2% to +2.5% and
cache hits by −1.6% to +1.7%. The two-selector C result rose 7.5%
(32 ms; candidate median absolute deviation 39 ms). Neither the plugin
body nor semantic module changed size for these unoptimized shapes.
The 16-field threshold helps repeated builds in both runs; the first-use
C result changes sign between runs. It is not a universal crossover.

The six-model, two-format project uses neither fast path. With a warm
standard library and an empty project cache, native went from 2,102 to
2,227 ms (+6.0%); C from 2,808 to 2,923 ms (+4.1%). The host plugin build
alone went from 1,412 to 1,544 ms and from 1,399 to 1,540 ms respectively.
The extra generator code has a real fixed cost. No-op builds stayed near
25 ms. Client edits went from 450 to 469 ms and 1,067 to 1,084 ms;
schema edits from 488 to 495 ms and 1,132 to 1,165 ms. The scale tests
exclude plugin compilation; do not extrapolate their speedups to small
clean projects.

## Runtime and correctness

Release builds, same counting allocator. Median ns/op over seven alternating
executions per revision, each reporting a median of seven samples. The
new fixtures decode populated JSON and verify all values. The mixed reader
uses 16 each of `int`, `uint8`, `bool` and non-inline `string`.

| Reader | C | Native | Allocations/op, both versions |
|---|---:|---:|---:|
| 128 ints | 8,026 → 7,831 | 13,365 → 12,512 | 0 |
| 64 mixed | 4,637 → 4,405 | 7,733 → 7,594 | 16 |
| 8 selectors | 628 → 585 | 921 → 882 | 0 |
| Packed, marked | 68 → 68 | 106 → 107 | 0 |
| JSON, borrowed, slice keys | 320 → 332 | 533 → 526 | 0 |
| MessagePack, borrowed | 158 → 153 | 270 → 268 | 0 |

Across the stock fixtures, median changes ranged from −7.0% to +4.0%.
No consistent slowdown across backends; small changes are not proof of
equivalence. All 476 runtime rows matched their paired operation counts,
checksums and allocations. No adapter changes.

The core and adapter suites passed, including negative diagnostics, examples
and the 186 independent checks (93 per backend). [Wide tests](../tests/twide.nim)
cover hooks, aliases, overflow, defaults, optionals, owned and borrowed
values. [Variant tests](../tests/tchoices.nim) round-trip all 256 positional
combinations and exercise named errors, inference and managed payloads.
