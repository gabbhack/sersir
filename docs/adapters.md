# Write a format reader

A parser understands the grammar of a document. A Sersir reader exposes
that document as records, sequences and scalar values.

The model's
`deserialize` overload asks the reader for each value in turn. Use a
[custom codec](codecs.md) when only one type needs a different representation.

## 1. Run a small parser

[reader.nim](../examples/reader.nim) reads a room's available seats. It
needs only Sersir and the Nimony standard library. Run it from the Sersir
checkout.

```sh
nimony c -r --path:src examples/reader.nim
```

The example splits a document into whitespace-separated tokens. Braces
enclose a record, brackets enclose a list, and a colon starts a key or
string. The other scalars are integers, `true`, `false` and `null`.

```text
{ :label :A3 :open true :seats [ 7 11 ] }
```

The program prints `A3 has 2 free seats` and checks four failures. Its
`when isMainModule` block runs only when you execute the file directly.

Import the same reader to decode a different model. Save this client as
`docs/client.nim` in the checkout and run `nimony c -r --path:src docs/client.nim`.

```nim
import sersir, ../examples/reader
import std/syncio

type Route {.deserialize(denyUnknownFields).} = object
  name: string
  stops: seq[string]

try:
  var source = initWords("{ :name :B12 :stops [ :Park :Museum ] }")
  let route = decode(source, Route)
  echo route.name, " has ", route.stops.len, " stops"
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

Output: `B12 has 2 stops`

## 2. Connect your parser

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

## 3. Implement the reader operations

Import `sersir/protocol` and check `SersirProtocolVersion` at compile time
as in the example. Export the operations beside the reader type with
`*`. Pass the reader as `var` to operations that use the cursor. They may
raise `SerdeFailure`. Nimony checks the [protocol signatures](../src/sersir/protocol.nim)
when compiling a call. No registration step is needed.

Start with `Deserializer` for scalar values, presence and containers.
Add `recordMode` and `nextField` to satisfy `NamedDeserializer`, then
`finishRead` for `Decoder`. Implement every required operation, even if a
format must reject an unsupported value.

| Call | What the reader does |
|---|---|
| `readString()`, `readBool()`, `readInt()` | Consume one value of the requested kind. Return an owned string, a boolean or an `int64`. Sersir checks narrower integer ranges. |
| `readPresence()` | For `Opt[T]`, consume `null` and return `false`. Otherwise leave the value for its codec and return `true`. |
| `recordMode(d)` | Return `NamedLayout()` for records with keys. This operation takes the reader by value. |
| `openRecord()` | Consume `{` or enter the current table. |
| `nextField(index, count)` | Return `ByName(name: key)` with the value still pending, or `NameEnd()` at the end. A named reader ignores the schema width `count`. |
| `closeRecord()` | Check and consume `}` or leave the table. |
| `openSeq()` | Enter the list. Return `UnknownCount()` for the token stream or `ExactCount(length: n)` for a known length. |
| `nextElement(index, count)` | Return `true` with one element pending, or `false` at the end. |
| `closeSeq()` | Check and consume `]` or leave the list. |
| `finishRead()` | Check that the entire document has been consumed. |

Follow the cursor at `:seats`. The record reader consumes the key and
leaves `[` for `openSeq`. The sequence codec calls `nextElement` at
positions 0, 1 and 2. The first two calls each lead to a `readInt`.
The last sees `]` and returns `false`, leaving the bracket for `closeSeq`.
The record then reports `NameEnd()` and `closeRecord` consumes `}`.
Even an empty container gets one end probe and one close.

Use `RecordPosition` for field indices and `ElementPosition` for sequence
indices. Both start at zero. The sequence codec passes the original
`ContainerSize` back to `nextElement`. For formats without field names,
see [positional records](design.md#implement-an-adapter).

Some formats prefix every option with a presence byte. Consume it even
for a present value. Only a reader that always advances on a successful
`readPresence` can mark that operation with `framedPresence`. The example
peeks at present values, so it leaves the marker off.

## 4. Finish one document

Construct a fresh reader with `initWords(input)`. The call
`decode(reader, Room)` reads one value and calls `finishRead` once after
success. A second value is `trailingData`. For a stream of messages,
give the reader one framed message at a time. Inside a custom codec use
`deserialize` for each child and leave finalization to `decode`.

Translate malformed syntax to `reject(invalidSyntax, message)` and valid
values of a different type to `reject(wrongType, message)`. Preserve the
parser's line and column in the message when available. Catch `SerdeFailure`
at the boundary, inspect `diagnostic(failure)` and discard the failed reader.

The example splits on whitespace and checks tokens as the model asks
for them. It reports `wrongType` for both `:yes` and `tru` in a boolean
field. A parser that validates the grammar first can report `invalidSyntax`
for the misspelling `tru`.

In the room example, changing `11` to `-1` still gives a valid integer.
The `uint16` codec rejects it with `outOfRange` and the enclosing codecs
supply `/seats/1`.

## 5. Check the contract

Start with fixed inputs for empty and nested containers, a wrong scalar
type, truncation and trailing data. Check both the error kind and the
path. The example uses `denyUnknownFields`. To ignore unknown keys,
implement `skipValue` so it validates and consumes one entire value.
Without it, a required skip fails with `unsupportedValue`.

The example buffers every token. Before accepting untrusted input,
[bound the input and traversal](limits.md), including skipped values.
For a full adapter, use [the conformance suite](conformance.md) to check
the reader against independent fixtures before adding a writer.
