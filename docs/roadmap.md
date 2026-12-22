# Sersir roadmap

Sersir is experimental. The [current API](../README.md) uses `SerdeFailure` at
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

## Planned

| Step | Goal |
|---|---|
| 0.4c | Add `transparent` wrappers and `flatten` fields. Resolve static key collisions at compile time. |
| 0.4d | Assess internal, adjacent and untagged sum layouts without speculative reads. |
| 0.4e | Add field and model validation, conversions and fallible conversions. Preserve error paths. |
| 0.5 | Add resource limits and expand adapter tests. |
| 0.6 | Evaluate runtime, buffer reuse and borrowing against the memory management benchmarks. |
| 0.7 | Validate extensibility with a third adapter. |
| 1.0 | Stabilize the public API. |

## Backend matrix

Test core, JSON and MessagePack on **C (`nimony c`) and native (`nimony n`)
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
Before restoring LLVM, verify the reproducers and all three packages on an
unpatched compiler. Check correctness before timing.

## Memory management benchmarks

Use the [paired harness](../bench/compile/memory.md) to compare stock `atomicArc`, `arc`, `orc` and `yrc` on
both backends with single-threaded, acyclic inputs. Cover flat and nested
reference models, long strings, sequences, partial failures and owned,
retained and borrowed paths where supported.

- Verify wire bytes, values, error paths, checksums, operation counts and
  zero-copy first. Check cleanup at each strategy's reclamation boundary.
- Measure compile time, sustained release ns/op and peak RSS with stock
  builds. Keep forced collections outside the timed loop. Measure allocations
  separately with the matching strategy counter.
- Hold inputs, allocator and unrelated flags constant. Include backend,
  strategy and instrumentation in cache keys and results. Compare strategies
  at one revision and revisions within a strategy.
