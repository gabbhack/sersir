# Ownership and performance

Nimony 0.6.5, Linux amd64. Pick the lifetime first; a parameter modifier is
not evidence of fewer copies. See [compiler findings](nimony-borrows.md).

| Mode | Policy |
|---|---|
| `x: T` | Ordinary read-only input. Do not spell it `x: in T` on this compiler. |
| `var T` | Mutate adapters, accumulators and producer state. Do not hold a slice into a reader while advancing it. |
| `out T` | Initialize a fresh destination on every successful path. `initSeen` sets up the flat reader. Never expose a half-decoded object to recover from an error. |
| `sink T` | Transfer slot values and streamed items. Last use may move; later reuse may force a copy. Move a finished buffer out of its writer. |
| `lent T` | Borrowed result only. Prefer `pairs` for lent map entries. A `lent T` accessor for `Borrowed.model` was rejected even with `byref`; keep `doc.value` as a field. |
| `openArray[E]` | Call-scoped input or direct `readonlyView` result tied to a stable first argument. Never a general owned result. |

## deser#21: text and bytes

[deser#21](https://github.com/gabbhack/deser/issues/21) needs different
lifetimes, not a hierarchy of visitor methods.

| Need | Text | Bytes |
|---|---|---|
| Own after return | `deserialize(d, string)` | `deserialize(d, seq[byte])` |
| Inspect within one call | `d.readChars(consume)` | `d.readByteSlice(consume)` |
| Borrow from a complete document | `TextSpan` | `ByteSpan` |
| Write without converting to an owned container | `openArray[char]` | `openArray[byte]` |

```nim
import sersir/derive

proc size(text: openArray[char]): int {.raises: SerdeFailure.} =
  if text.len == 0: reject(invalidValue, "empty label")
  result = text.len

proc readSize[D: Deserializer](d: var D): int {.raises: SerdeFailure.} =
  d.readChars(size)

serde:
  type Label = object
    width {.deserializeWith(readSize).}: int
```

`applyChars` / `applyBytes` can lend storage for the call. Otherwise the core
reads an owned value first. Return an independent result. Never retain the
argument: decoding or refilling a stream can invalidate it immediately.

## Borrow a document

`decodeBorrowed(input, d, T)` returns `Result[Borrowed[T,E], SerdeError]`.
Pass the **same slice** the adapter reads. `input` comes first because a view
result borrows the first argument. The cursor is mutable and never escapes.

```nim
import sersir
import std/assertions
from packed import fromPackedBorrowed

let wire = [3'u8, 10, 20, 30]
case fromPackedBorrowed(wire, ByteSpan)
of Ok(doc): assert doc[doc.value] == [10'u8, 20, 30]
of Err(e): assert false, e.message
```

Keep the original buffer stable and alive; keep the document by value.
A `Span[E]` stores an offset and count, no pointer, allocator or reference
count. `span` checks bounds, `doc[part]` resolves the range read-only. A span
is relative, not branded: never mix documents. `slice` panics on a range
outside its document. `fits` is available for adapter validation.

Use `seq[TextSpan]`, **not** `seq[openArray[char]]`. Nimony does not track
nested borrows behind `seq`, `ref` or `ptr`. Do not wrap a read-only accessor
in a template. A borrow is not shared ownership, a mutable buffer lease or a
promise that the surrounding model allocates nothing.

## Field staging

The plugin stores each field in a private variant slot. `filled` consumes
its argument; `takeField` consumes the slot. Neither operation goes through
`std/opt.some(v: T)` or a pattern-bound copy. A [regression test](../tests/tderive.nim)
checks the buffer address from a field hook through the final result. This
changes staging only: an explicit `Opt[T]` is still a user-level option.

## Measurements

`NIMONY=../nimony/bin/nimony bench/run.sh` builds release C and native with
`-d:nimTypeNames`. [counted.nim](../bench/counted.nim) includes the stock
atomic ARC strategy and exposes the current thread's allocator counter in the
benchmark **only**. Counts include blocks freed during the loop, unlike live
heap size. Time: median of seven batches after warm-up; checksums keep work
observable. These are instrumented microbenchmarks, not throughput guarantees.

The [Packed fixture](../bench/codecs.nim) decodes four fields including an
inline label. On `e5cbbd77` both readers measured 0 allocations per message;
flat decoding previously allocated one presence vector. Moving the completed
output reduced generated writes from 2 allocations to 1. Do not extrapolate
to longer strings, spill masks, escaped text, errors or growing containers.
