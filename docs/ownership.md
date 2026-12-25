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

type SizeCodec = object
proc deserialize[D: Deserializer](d: var D; t: typedesc[int]; c: typedesc[SizeCodec]): int {.raises: SerdeFailure.} =
  d.readChars(size)

type Label {.deserialize.} = object
  width {.with(SizeCodec).}: int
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
values through `std/opt.some` or a pattern-bound copy. A
[regression test](../tests/tderive.nim) checks the buffer address from a
field hook through the final result. An explicit `Opt[T]` is still a
user-level option. Its decoder calls the installed `std/opt.some` directly:
the pinned library takes `T` (one possible duplication), newer versions
accept `sink T`. Do not erase this distinction with a fixed procedure type.

## Reuse a writer buffer

For repeated messages use `toJsonInto(output, value)` with a `var string` or
`toMsgPackInto(output, value)` with a `var seq[byte]`. Supply a separate
destination. Consume the previous message before replacing it. The writer
takes the emptied buffer and returns its storage on success. A failure
leaves an empty destination and preserves the structured error. There is
no capacity guarantee. For spans pass the whole document and keep its
source separate from the destination.

A growing message, shared string storage or a custom codec can still
allocate. See the [measurements](../bench/compile/README.md#measurements)
for the tested workloads and their limits.
