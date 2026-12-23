# Sersir roadmap

The [current API](../README.md) uses `SerdeFailure` at
complete-message boundaries and [Protocol 2](../DESIGN.md#compatibility-boundary).

## Completed

- **0.3:** measured build costs and [reduced generated reader work](../DESIGN.md#generated-readers).
- **0.4a:** [bound annotations in the model module](https://github.com/gabbhack/sersir/pull/4)
  to fix [cross-module defaults](https://github.com/gabbhack/sersir/issues/3).
- **0.4a.1:** [isolated internal operations](https://github.com/gabbhack/sersir/pull/5)
  while keeping ordinary codecs and adapter hooks open.
- **0.4a.2:** isolated [JSON](https://github.com/gabbhack/sersir_json/pull/2)
  and [MessagePack](https://github.com/gabbhack/sersir_msgpack/pull/2) state from client defaults.
- **0.4a.3:** recorded the [Result baseline](https://github.com/gabbhack/sersir/pull/7)
  for all four [memory management strategies](#memory-management-benchmarks).
- **0.4b:** [return values directly](migration.md) across core, JSON and
  MessagePack. See the [paired comparison](../bench/compile/propagation.md).
- **0.4c:** [transparent wrappers and flattened records](annotations.md#transparent-wrappers-and-flat-records).
  See the [three-way comparison](../bench/compile/layouts.md).
- **0.4d:** [internal, adjacent and untagged native sums](models.md#choose-a-named-sum-layout) in one pass.
- **0.4e:** [validation and typed conversions](conversions.md) with structured diagnostics.
- **Compiler audit:** [keep the pin and pragma recovery](compiler.md) until the reader regression is fixed.
- **0.5:** [bound input and container work](limits.md) across owned, borrowed, skipped and streamed reads.
- **0.6:** [reuse writer and stream storage](ownership.md#reuse-a-writer-buffer) and check allocation counts.
- **0.7:** verify [positional messages](https://github.com/gabbhack/sersir_postcard)
  using [a single model across three adapters](../tests/integration/positional/reading.nim).

## 1.0 release candidate

The [compatibility guide](release.md) defines the stable source surface,
Protocol 2 obligations, schema evolution and the release checks. Borrowed
documents retain the [compiler restrictions](ownership.md#borrow-a-document).
Revisit pragma recovery only after the [reader regression](compiler.md)
clears on an unpatched compiler.

## Backend matrix

Test core, JSON, MessagePack and Sersir Postcard on **C (`nimony c`) and native (`nimony n`)
only**, in debug and release. Run `nimony check` separately. Compare example,
conformance, wire, error and borrowing tests across backends. Use the
[benchmark harness](../bench/compile/README.md) for clean builds, first use,
no-op rebuilds, client and schema edits, release latency and allocations.
Pair revisions with isolated caches and matching flags. Follow the
[evidence policy](../CONTRIBUTING.md#research-artifacts).

**LLVM remains suspended** for tests, CI, benchmarks and release criteria
until the pinned Nimony revision includes upstream fixes for
[#3595](https://github.com/nim-lang/nimony/issues/3595),
[#3596](https://github.com/nim-lang/nimony/issues/3596),
[#3597](https://github.com/nim-lang/nimony/issues/3597) and
[llms#231](https://github.com/planetis-m/nimony-bugs-llms/issues/231).
Before restoring LLVM, verify the reproducers and all four packages on an
unpatched compiler. Check correctness before timing.

## Memory management benchmarks

The [paired study](../bench/compile/propagation.md) compares complete
Protocol 1 and 2 calls on C and native for atomicArc, arc, orc and yrc.
The [harness](../bench/compile/memory.md) keeps stock timings separate
from matching-strategy counters and checks cleanup, wire bytes, borrowing
and diagnostics on both revisions. Cycles, shared references across threads
and application-specific workloads remain out of scope.
