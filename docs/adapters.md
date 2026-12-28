# Write a format adapter

Read a bus route, add a stop and write it back. The model stays the same
when you replace the parser and writer.

## 1. Run a small adapter

Save [words.nim](../examples/words.nim) next to `route.nim` in a
[project with Sersir installed](start.md#install). Put this code in
`route.nim` and run `nimony c -r route.nim`.

```nim
import sersir, words
import std/syncio

type Route {.serde(denyUnknownFields).} = object
  name: string
  stops: seq[string]

try:
  var reader = initWords("{ :name :B12 :stops [ :Park :Museum ] }")
  var route = decode(reader, Route)
  route.stops.add("Library")
  var writer = WordWriter()
  echo encode(writer, route)
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

Output: `{ :name :B12 :stops [ :Park :Museum :Library ] }`

Braces enclose records. Brackets enclose lists. A colon starts a key
or string. Whitespace separates tokens. Run `nimony c -r words.nim`
itself to see a second model with numbers and nullable fields.

## 2. Connect your parser and writer

The reader keeps a list of tokens and its current position. `peek` sees
the next token, `take` consumes it, and `emit` appends one token to the
writer. Here is the full implementation for a boolean in `words.nim`.

```nimrod
proc readBool*(d: var Words): bool {.raises: SerdeFailure.} =
  case d.take()
  of "true": true
  of "false": false
  else: reject(wrongType, "expected a boolean")

proc writeBool*(s: var WordWriter; x: bool) = s.emit($x)
```

- **Token stream.** Keep one token of lookahead. Handle separators and
  escapes in the parser. Return decoded keys and strings.
- **Parsed tree.** Keep a stack of parent nodes and child indices. Each
  field or element selects the next child. Closing a nested container
  restores its parent.
- **Writer.** Emit one token at a time or collect child nodes in the
  current container. `finishWrite` can join the tokens or print the tree.

For example, let a TOML parser resolve dotted keys, table headers and
duplicate definitions. Expose a table as a named record and an array
of tables as a sequence of records. Choose a representation for dates
or reject them with `unsupportedValue`. For formats that allow repeated
keys, preserve each occurrence so the model can detect duplicates.

## 3. Implement both directions

Import `sersir/protocol` and check `SersirProtocolVersion` at compile time
as in the example. Export the operations beside their types with `*`.
Pass the reader and writer as `var` when advancing the cursor or appending
output. Operations may raise `SerdeFailure`. Nimony checks the
[protocol signatures](../src/sersir/protocol.nim) at compile time.

- `Deserializer` reads scalars, presence and containers. Add `recordMode`
  and `nextField` for `NamedDeserializer`, then `finishRead` for `Decoder`.
- `Serializer` writes scalars, presence and containers, including field
  names. Add `recordMode` for `NamedSerializer`, then `finishWrite` for
  `Encoder[string]`.

Both `recordMode` overloads take their argument by value and return
`NamedLayout()`. Formats without field names use
[positional records](design.md#implement-an-adapter).

| Value or event | Reader | Writer |
|---|---|---|
| Scalar | `readString()`, `readBool()` or `readInt()` consumes a token. Integers use `int64`. | `writeString(x)`, `writeBool(x)` or `writeInt(x)` emits a token. |
| Option | `readPresence()` consumes `null` and returns `false`, or leaves the child pending and returns `true`. | `writePresence(false)` emits `null`. After `writePresence(true)` the codec writes one child. |
| Record | `openRecord()` consumes `{`. | `beginRecord(count)` emits `{`. |
| Field | `nextField(index, count)` returns `ByName(name: key)` or `NameEnd()`. A named reader ignores the schema width. | `writeField(index, name)` emits the key. |
| Record end | `closeRecord()` checks and consumes `}`. | `endRecord()` emits `}`. |
| Sequence | `openSeq()` consumes `[` and returns `UnknownCount()` or `ExactCount(length: n)` for known lengths. | `beginSeq(count)` emits `[`. |
| Element | `nextElement(index, count)` returns whether a child follows. | `writeElement(index)` can emit a separator. Here `finishWrite` handles spacing. |
| Sequence end | `closeSeq()` checks and consumes `]`. | `endSeq()` emits `]`. |

In the room example in `words.nim`, follow `:seats [ 7 11 ]`. On write, the record codec calls `writeField`
for `seats`. The sequence codec calls `beginSeq(2)`, then `writeElement`
before each integer and finally `endSeq`. The writer receives exact counts
even though this format omits them from the document.

On read, `nextField` consumes the key and leaves `[` for `openSeq`.
The sequence codec passes the original `ContainerSize` to `nextElement`
at positions 0, 1 and 2. The first two calls lead to `readInt`. The last
sees `]` and returns `false`, leaving the bracket for `closeSeq`. Even
an empty container gets one end probe and one close. Both directions use
zero-based `RecordPosition` for fields and `ElementPosition` for elements.

## 4. Finish one document

Use a fresh reader or writer per document. `decode(reader, T)` calls
`deserialize` for one value and then `finishRead` to reject trailing input.
`encode(writer, value)` calls `serialize` and returns the output of
`finishWrite`. Each finalizer runs once after success. Nested codecs
call `deserialize` or `serialize` for each child and leave the document
open for their caller.

For a stream, give the reader one framed message at a time. Catch
`SerdeFailure` at the boundary, inspect `diagnostic(failure)` and discard
the failed adapter. Bytes already sent to a stream cannot be recalled.

## 5. Check errors and round trips

Check both directions against independent fixtures as well as a round
trip. The room example checks the error kind and path for both reads and writes.

- **Invalid input.** Use `invalidSyntax` for malformed input and `wrongType`
  for a valid value of the wrong kind. The small parser checks tokens on
  demand and reports `wrongType` for both `:yes` and `tru` in a boolean
  field. A full parser can report the misspelling's line and column.
- **Range errors.** Changing `11` to `-1` still gives a valid integer.
  The `uint16` codec rejects it with `outOfRange` at `/seats/1`.
- **Unrepresentable text.** The writer checks keys and strings for the
  same whitespace that the parser splits on. A label of `A 3` fails with
  `unsupportedValue` at `/label`. An empty string is a single `:` token.
- **Nested options.** This format has one null token. The writer tracks
  a pending present value and rejects `some(none)` because it would decode
  as `none`. The reader peeks at present values. Reserve `framedPresence`
  for readers that always advance on a successful `readPresence`.

The example uses `denyUnknownFields`. To ignore unknown keys, implement
`skipValue` so it validates and consumes one entire value. Without it, a
required skip fails with `unsupportedValue`. Before accepting untrusted
input, [bound the input and traversal](limits.md), including skipped
values. Use [the conformance suite](conformance.md) to check a full
adapter's reader and writer independently.
