# Sersir Protocol 4

Check at compile time whether a writer can emit named fields and
finish a document as a string. Then exercise it on an empty list.

```nim
import std/syncio
import sersir/protocol
import sersir_json/writer

when JsonWriter[string] is NamedSerializer and JsonWriter[string] is Encoder[string]:
  var w = writer("")
  try:
    w.beginSeq(0)
    w.endSeq()
    echo w.finishWrite()
  except SerdeFailure as failure:
    echo diagnostic(failure).message
else:
  {.error: "Check the writer signatures".}
```

Output: `[]`

For the version check and a complete implementation, [build a text
reader and writer](adapters.md).

## Compatibility boundary

The protocol number versions the source API. It never appears in a
message. [Version stored data](conformance.md#schema-driven-messages) separately.

- Base concepts, event signatures and order, diagnostic paths and
  finalization are stable within this protocol version.
- Optional capabilities extend an adapter. Existing adapters keep their
  original behavior when they omit them.
- Import `sersir` for models, `sersir/core` for hand-written codecs and
  `sersir/protocol` for adapters. Generated symbols, `sersir/layout` and
  the plugin's internal data structures can change.

## Implement an adapter

Export operations beside the reader and writer types. Follow the
[concept declarations](../src/sersir/protocol.nim). An operation may
raise `SerdeFailure` or have a narrower effect.

| Value | `Serializer` | `Deserializer` |
|---|---|---|
| Scalar | `writeBool`, `writeInt(int64)`, `writeString` | `readBool`, `readInt`, `readString` |
| `Opt[T]` | `writePresence(present)` then one child if present | `readPresence()` then one child if true |
| Sequence | `beginSeq(count)`, `writeElement(i)` + child, `endSeq()` | `openSeq()` → count, `nextElement(i, count)` + child, `closeSeq()` |
| Record | `recordMode -> NamedLayout` or `PositionalLayout`, `beginRecord(count)`, `writeField(i, name)` + child, `endRecord()` | `recordMode`, `openRecord()`, `nextField(i, count)` (`NamedField` / `PositionalField`) + child, `closeRecord()` |

Write counts and record widths are `int`. Indices start at zero. Use
`ElementPosition(i)` for sequences, `RecordPosition(i)` for fields (including
static fields) and `PairPosition(i)` for both sides of a map entry. Do not
convert between domains. `openSeq` and `openMap` return a `ContainerSize`.
Use `ExactCount(length: n)` for a length prefix or `UnknownCount()` for a stream.
Pass that size to `nextElement` or `nextKey` unchanged. The required `nextElement` and
`nextField` operations consume framing, **never** the child.
Return `false`, `NameEnd()`, or `IndexEnd()` at end, including for empty containers. The
caller probes once past the last child, then calls `close*` to validate the
terminator. Never return a negative exact count. `exactSize(size)` rejects both
negative and unknown sizes for readers requiring an exact count.
`NamedDeserializer` returns `NamedField` (`NameEnd()` / `ByName`) and ignores
the caller's field count. `PositionalDeserializer` returns `PositionalField`
(`IndexEnd()` / `ByIndex`) and validates the active layout width. Never assume
a count supplied by untrusted input is a safe allocation size.

Only complete messages require `Encoder[Output]` (`finishWrite(): Output`)
or `Decoder` (`finishRead()` validates the tail). `encode` / `decode` return
`Output` / `T` and declare `{.raises: SerdeFailure.}`. For a streaming
writer `Output` may be a byte count. Discard an adapter after failure.
Stream writes and consumer side effects cannot be rolled back.

### Optional capabilities

The [protocol reference](../src/sersir/protocol.nim) lists the optional
operations and their fallbacks. Specialization selects them at compile time.
Both directions must agree on layout, including native byte strings.
`readTextSpan` and `readByteSpan` return offsets into the exact input of
`decodeBorrowed`. Reject unavailable or transformed data. Never mark a peek
with `framedPresence` (see [recursive options](#recursive-options)).

### Native maps

Records describe schema fields. Maps describe key/value pairs. Neither implies
support for the other. The optional `MapSerializer` and `MapDeserializer`
concepts extend the baseline without changing existing adapters.

| Step | Write | Read |
|---|---|---|
| Start | `beginMap(pairCount)` | `n = openMap()` (exact or unknown pair count) |
| Key | `writeKey(i)` then serialize `K` | `nextKey(i, n)` then deserialize `K` if true |
| Value | `writeValue(i)` then serialize `V` | `nextValue(i)` then deserialize `V` |
| End | `endMap()` | `closeMap()` after `nextKey` returns false |

Both children are ordinary values. Framing hooks never read or write a child.
Indices count **pairs**, starting at zero. A named object key remains a string,
even on adapters whose maps accept other types.

### Generated key dispatch and optional accelerator

A named reader (`NamedDeserializer`) may implement a single optional
accelerator, `nextMatchedField(index, names, expected, plan, canSkip): MatchedField`,
alongside the required `nextField`. The arguments after `index` are the
byte-sorted `openArray[string]` (empty for zero-field records), a `SpellingHint`,
an opaque `openArray[KeyPlanEntry]` plan and a `bool` (`canSkip`). The reader
must consume the same framing and charge the same budgets as `nextField`.
Choose a result according to the key.

- `MatchHit(spelling: id)`. The generator checks `SpellingId` bounds before
  indexing, maps aliases to one slot and preserves the actual spelling for
  diagnostics. Known skipped fields must still reach duplicate detection.
- `MatchEnd()` at the terminator, or `MatchUnknown(name: key)` with an owned
  name and the value still unread.
- Only if `canSkip`, `MatchSkipped()` after consuming an **unknown** key and
  its complete value. Prepend the actual key if skipping the value fails.
  The generator counts the item once. Strict schemas, unknown-key hooks,
  internal tags and non-skippable readers never set `canSkip`.

If `expected.found`, `expected.id` is a spelling index for a possible next nonempty key
consisting of ASCII letters, digits, dot, dash or underscore (see `canHint`). Use it only after
an exact wire comparison. A miss must leave the cursor unchanged. Pass `names`
and `plan` unmodified to `matchKey(key, names, plan)` from `sersir/keys`. The
hashing algorithm remains internal to Sersir. No key borrow crosses a cursor
mutation. For derived fields, a writer may also implement
`writeStaticField(index, key)` with a `static[string]` name.

## Collections and streaming

- `seq[T]` builds an owned collection. Fixed `array[N,T]` and tuples (including
  named tuples) use sequence framing and reject missing or extra elements.
  Reading these fixed products requires defaultable storage. A non-nil
  reference has no implicit default. Supply `default(Node)` for fixed
  products containing a required `Node` reference or use `seq[Node]`.
  An empty `array[0, Node]` needs no initializer.
- `import sersir/maps` adds `Table[K,V]` for `Keyable` keys with codecs.
  String keys prefer named records (`nextField` receives width zero until
  `NameEnd` with the actual key in paths). Otherwise require native maps or
  return `unsupportedValue`. Never stringify keys. Reject a duplicate after
  decoding its key, before reading its value. Native paths use `/i/key` and
  `/i/value`, not key representations. Table order is not canonical.
- `import sersir/series` for `d.readSeries(T, state, consume)` and
  `s.writeSeries(count, state, produce)`. These process one sequence value,
  not an entire message. The caller owns `state`, the cursor and finalization.
  `consume(state: var C; item: sink T)` takes each decoded item synchronously.
  `produce(state: var C): T` runs exactly `count` times on success. A failure
  stops traversal and adds the item index.

## Paired schema boundary

A [paired declaration](annotations.md#paired-and-directional-declarations)
must restore every omitted field. Each emitted key must identify the
same field on read. Selectors, positions and representations must agree
even if the client calls only one direction.

A read-only child stays read-only through `flatten`, `Opt` and `seq`.
Match the parent direction or supply a representation with `with(C)` or
`via(W)`. For asymmetric messages, use [separate request and response types](../examples/README.md#prepare-an-issue-update).

Sersir checks the signatures of [hand-written codecs](codecs.md). A
string writer and a record reader can both type-check but fail together
with `wrongType`. [Test against independent fixtures](conformance.md#choosing-fixtures).

## Recursive options

Use `{.framedPresence.}` on `readPresence` only when both possible
results advance the cursor. A recursive transparent chain through
`Opt` needs this guarantee. A reader that just peeks for null can
finish the chain on absence but rejects presence with `unsupportedValue`
to avoid reading the same token again.

## Errors

Use `reject(kind, message)` inside a traversal and
[add a path segment](codecs.md#4-compose-values-and-report-errors)
for a nested failure. See [error kinds](limits.md#find-the-failing-field)
for how to classify a failure. A length prefix can reveal truncation
earlier than an end marker. Test both cases in the [adapter suite](conformance.md).
