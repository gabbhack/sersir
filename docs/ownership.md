# Ownership and performance

Nimony 0.6.5, Linux amd64. Pick the lifetime first; a parameter modifier is
not evidence of fewer copies.

| Mode | Policy |
|---|---|
| `x: T` | Ordinary read-only input. Do not spell it `x: in T` on this compiler. |
| `var T` | Mutate adapters, accumulators and producer state. Do not hold a slice into a reader while advancing it. |
| `out T` | Initialize a fresh destination on every successful path. Never expose a half-decoded object to recover from an error. |
| `sink T` | Transfer slot values and streamed items. Last use may move; later reuse may force a copy. Move a finished buffer out of its writer. |
| `lent T` | Borrowed result only. Prefer `pairs` for lent map entries. Access the model through `doc.value`. |
| `openArray[E]` | Call-scoped input or direct `readonlyView` result tied to a stable first argument. Never a general owned result. |

## Text and bytes

Choose a representation by how long the data must live.

| Need | Text | Bytes |
|---|---|---|
| Own after return | `deserialize(d, string)` | `deserialize(d, seq[byte])` |
| Inspect within one call | `d.readChars(consume)` | `d.readByteSlice(consume)` |
| Borrow from a complete document | `TextSpan` | `ByteSpan` |
| Write without converting to an owned container | `openArray[char]` | `openArray[byte]` |

```nim
import sersir

proc size(text: openArray[char]): int {.raises: SerdeFailure.} =
  if text.len == 0: reject(invalidValue, "empty label")
  result = text.len

proc readSize[D: Deserializer](d: var D): int {.raises: SerdeFailure.} =
  d.readChars(size)

type Label {.serde.} = object
  width {.deserializeWith(readSize).}: int
```

`applyChars` / `applyBytes` can lend storage for the call. Otherwise the core
reads an owned value first. Return an independent result. Never retain the
argument: decoding or refilling a stream can invalidate it immediately.

## Borrow a document

`decodeBorrowed(input, d, T)` returns `Borrowed[T,E]`.
Pass the **same slice** the adapter reads. `input` comes first because a view
result borrows the first argument. The cursor is mutable and never escapes.

```nim
import sersir
import std/assertions
from packed import fromPackedBorrowed

let wire = [3'u8, 10, 20, 30]
try:
  let doc = fromPackedBorrowed(wire, ByteSpan)
  assert doc[doc.value] == [10'u8, 20, 30]
except SerdeFailure as e: panic diagnostic(e).message
```

Keep the original buffer stable and alive; keep the document by value.
A `Span[E]` stores an offset and count, no pointer, allocator or reference
count. `span` checks bounds, `doc[part]` resolves the range read-only. A span
is relative, not branded: never mix documents. `slice` panics on a range
outside its document. `fits` is available for adapter validation.

Use `seq[TextSpan]`, **not** `seq[openArray[char]]`. Nimony does not track
nested borrows behind `seq`, `ref` or `ptr`. The pinned compiler can miss an
[escaping field](https://github.com/nim-lang/nimony/issues/3575) or lose
[read-only access through a field or template](https://github.com/nim-lang/nimony/issues/3576).
Do not wrap read-only accessors in templates. A borrow is not shared
ownership, a mutable buffer lease or a promise of zero allocations.

## Field staging

The plugin stores each field in a private variant slot. `filled` consumes
its argument; `takeField` and `takeReady` consume slots without routing
values through `std/opt.some(v: T)` or a pattern-bound copy. A
[regression test](../tests/tderive.nim) checks the buffer address from a
field hook through the final result. An explicit `Opt[T]` is still a
user-level option.

## Measurements

[`tools/ci.sh bench`](../bench/compile/README.md) builds release C and native with
`-d:nimTypeNames`. [counted.nim](../bench/counted.nim) includes the stock
atomic ARC strategy and exposes the current thread's allocator counter in the
benchmark **only**. Counts include blocks freed during the loop, unlike live
heap size. Time: median of seven batches after warm-up; checksums keep work
observable. These are instrumented microbenchmarks, not throughput guarantees.

The [Packed fixture](../bench/codecs.nim) compares both registration forms on
four fields with a short inline label. It also measures writes to a growing
output sequence. Do not extrapolate to longer text, escaped data or errors.

## Reuse a writer buffer

For repeated messages use `toJsonInto(output, value)` with a `var string` or
`toMsgPackInto(output, value)` with a `var seq[byte]`. Supply a separate
destination. Consume the previous message before replacing it. The writer
takes the emptied buffer and returns its storage on success. A failure
leaves an empty destination and preserves the structured error. There is
no capacity guarantee. For spans pass the whole document and keep its
source separate from the destination.

Run `tools/ci.sh bench ../sersir_json` and `tools/ci.sh bench ../sersir_msgpack`
with the [integration revisions](../.github/workflows/ci.yml). The following
counts held on both C and native for seven batches of 10,000 writes after
warm-up on Nimony `e5cbbd77`. Each adapter uses its own fixed record.
The runners check the result and fail on any allocation in the reused path.

| Record | Fresh output, allocator calls | Reused output, allocator calls |
|---|---:|---:|
| JSON | 210,000 | 0 |
| MessagePack | 280,000 | 0 |

A growing message, shared string storage or a custom codec can still
allocate. The JSON stream reader also reuses its scalar buffer and lends
plain text to `readChars` until the callback returns. It still copies bytes
from the refill buffer. Escaped text can require separate storage.

The MessagePack reader now initializes a checked cursor with `out`.
Inspection of release code on Linux amd64 found that C eliminated a
whole-cursor copy. Native still copied the temporary. Do not infer native
speedups from the parameter mode. See the [earlier error propagation
study](../bench/compile/propagation.md) for the cost of switching to
`.raises` and the [benchmark method](../bench/compile/memory.md) for matched
memory manager comparisons.

## End-to-end costs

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
