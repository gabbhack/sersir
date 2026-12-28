# Sersir Protocol 4

An adapter handles the syntax of a format. A codec reads or writes one
value through that adapter. Put a version check in the adapter module so
incompatible clients fail at compile time.

```nim
import std/syncio
import sersir/protocol

when SersirProtocolVersion != 4:
  {.error: "This adapter requires Sersir Protocol 4".}

echo "Sersir Protocol ", SersirProtocolVersion
```

Output: `Sersir Protocol 4`

For a working example, [build a text reader and writer](adapters.md).
For changes to an existing adapter, see the [migration guide](release.md#moving-from-protocol-3-to-4).

## Compatibility boundary

The protocol number versions the source API. It never appears in a
message. [Version stored data](release.md#wire-and-data-versioning) separately.

- Base concepts, event signatures and order, diagnostic paths and
  finalization are stable within this protocol version.
- Optional capabilities extend an adapter. Existing adapters keep their
  original behavior when they omit them.
- Use the [public imports](release.md#choose-a-boundary). Generated
  symbols, `sersir/layout` and the plugin's internal data structures can
  change. [Borrowed documents](ownership.md#borrow-a-document) are experimental.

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
with `framedPresence` (see [recursive options](#structural-annotations)).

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

Use one marker on the type. The compiler checks a shared declaration
even when the application only calls one direction.

| Marker | What the compiler checks |
| --- | --- |
| `{.serde.}` | Each emitted key resolves to the same field on read. Positions, selectors, exclusions and representations agree. Every permitted absence has a restoration rule. |
| `{.deserialize.}` | Read-only options are allowed. A response may contain more fields than the model. |
| `{.serialize.}` | Write-only names, skips and predicates are allowed. `skipSerializeIf` runs once for the field. |

Use [separate request and response types](start.md#use-different-request-and-response-types)
when reads and writes have different shapes. A read-only child stays
read-only through `flatten`, `Opt` and `seq`. Give the parent a matching
direction or supply a representation with `with(C)` or `via(W)`.

Sersir checks the signatures of [hand-written codecs](codecs.md).
Test both directions against independent fixtures. A writer that emits
a string and a reader that expects a record can both type-check and
then fail with `wrongType`. A successful read can also drop unknown
keys and reset skipped fields.

### Missing and null values

| Declaration | Key absent | Key present |
| --- | --- | --- |
| `Opt[T]` | `missingField` | Null reads as `none`. Writing `none` keeps the key. |
| `defaultValue` or `defaultWith` | Use the default or call the factory once | Validate the actual value, including null. |
| `omitNone` | Restore outer `none` | Pass the value through the option codec. Omit outer `none` on write. |
| `skipped` | Use explicit restoration or a valid default | Validate and skip the value. Repeated keys still fail. |

`omitNone` needs a named, ordinary option field without a default.
JSON and MessagePack reject `some(none)` with `unsupportedValue`.
Postcard writes independent presence flags.

### Structural annotations

A [transparent wrapper](annotations.md#transparent-wrappers-and-flat-records)
forwards one field to a value codec. A flattened record contributes
its fields to the enclosing record. The enclosing reader handles
unknown keys and collisions.

Use `{.framedPresence.}` on `readPresence` only when both possible
results advance the cursor. A recursive transparent chain through
`Opt` needs this guarantee. A reader that just peeks for null can
finish the chain on absence but rejects presence with `unsupportedValue`
to avoid reading the same token again.

### Generated readers

For [tagged variants](models.md#choose-a-named-sum-layout), a leading tag
chooses the payload codec. The internal tag occupies the first field.
An adjacent tag and content use a separate two-field envelope. Untagged
variants require unambiguous fields. Positional readers use the constructor
ordinal.

Readers distinguish a missing field from a present `none`. They collect
fields before constructing the selected variant. Defaults apply to missing
keys only. See [model annotations](annotations.md) for aliases and hooks.

## Errors

Use `reject(kind, message)` inside a traversal. Add one unescaped field
name or index with `atPath`. It escapes `~` and `/` on failure and
preserves the nested path.

| Condition | Kind |
| --- | --- |
| Malformed syntax or framing | `invalidSyntax` |
| Valid value of another type | `wrongType` |
| Numeric overflow | `outOfRange` |
| Extra input after a document | `trailingData` |
| Representation unavailable in the format | `unsupportedValue` |

[Catch the first failure](limits.md) at the message boundary and discard
the cursor. A length prefix can reveal truncation earlier than an
end marker. Test both cases in the [adapter suite](conformance.md).
