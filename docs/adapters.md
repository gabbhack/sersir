# Write a format adapter

A format adapter turns input into records, sequences and scalars and
writes those values back in the format's syntax. The same adapter works
with many models. Use a [custom codec](codecs.md) when only one type
needs a different representation.

## 1. Run a small adapter

[words.nim](../examples/words.nim) writes a room's available seats,
checks the exact text and reads it back. Run it from the Sersir checkout
with the core library and the Nimony standard library.

```sh
nimony c -r --path:src examples/words.nim
```

The program prints one document.

```text
{ :label :A3 :open true :seats [ 7 11 ] }
```

Whitespace separates tokens. Braces enclose a record, brackets enclose a
list, and a colon starts a key or string. The other scalars are integers,
`true`, `false` and `null`.

The room example runs inside `when isMainModule`. Import the adapter to
read a different model, add a stop and write the updated route. Save this
client as `docs/client.nim` in the checkout and run
`nimony c -r --path:src docs/client.nim`.

```nim
import sersir, ../examples/words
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

## 2. Connect your parser and writer

Keep the parser's state in a reader object. In the example, `Words` holds
the tokens and a position. `peek` checks for premature end of input.
`take` advances past one token. Replace those operations with access to
your own parser.

- **Token stream.** Keep one token of lookahead. Handle separators and
  escapes in the parser. Return decoded keys and strings to Sersir.
- **Parsed tree.** Keep the current node and a stack of open containers.
  Each stack entry tracks the parent node and the next child index. On
  entering a container, push a frame. Each successful field or element
  probe advances the index and selects the child as the current node.
  A field probe also returns the key. Reading a scalar consumes that node.
  Closing a nested container restores the parent frame.

For example, let a TOML parser resolve dotted keys and table headers
and reject duplicate definitions. Expose a table as a named record and
an array of tables as a sequence of records. Decide how to represent
dates and times, or reject them with `unsupportedValue`. For formats
that allow repeated keys, preserve each occurrence so the model can
detect duplicates.

On output, `WordWriter` collects one token at a time. Its `emit` helper
appends a token and `finishWrite` joins the tokens with a single space.
For a format with a tree-based printer, collect child nodes in the
current container and pass the completed root to the printer.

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

Follow `:seats [ 7 11 ]`. On write, the record codec calls `writeField`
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
trip. The example checks the error kind and path for both reads and writes.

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
