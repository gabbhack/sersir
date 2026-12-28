# Ownership and performance

Choose the lifetime of the decoded value. Start with owned strings and
sequences when passing data to another task or storing it for later.

## Text and bytes

| Need | Text | Binary data |
|---|---|---|
| Keep the decoded value | `string` | `seq[byte]` |
| Inspect it in one callback | `d.readChars(consume)` | `d.readByteSlice(consume)` |
| Read from a stable input document | `TextSpan` | `ByteSpan` |
| Write a slice | `openArray[char]` | `openArray[byte]` |

### Inspect text during a read

Reject an empty title and keep only its size in UTF-8 bytes.

```nim
import sersir, sersir_json
import std/syncio

type TitleSize = distinct int

proc size(text: openArray[char]): int {.raises: SerdeFailure.} =
  if text.len == 0:
    reject(invalidValue, "Expected a title")
  text.len

proc deserialize[D: Deserializer](d: var D; t: typedesc[TitleSize]): TitleSize
    {.raises: SerdeFailure.} =
  TitleSize(d.readChars(size))

type Issue {.deserialize.} = object
  title: TitleSize

try:
  let issue = fromJson("""{"title":"Fix search"}""", Issue)
  echo int(issue.title)
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

Output: `10`

Match the callback signature, including `{.raises: SerdeFailure.}`.
Return an independent result. Advancing the reader or refilling a stream
can invalidate the slice. Adapters can lend storage through `applyChars`
or `applyBytes`. Otherwise Sersir reads an owned value for the call.

## Borrow a document

Borrow the plain login from the JSON input and decode the escaped display
name into an owned string. Pass the whole document to the writer.

```nim
import sersir, sersir_json
import std/[assertions, syncio]

type User {.serde.} = object
  login: TextSpan
  name: string

let input = """{"login":"octocat","name":"The\u0020Octocat"}"""
try:
  let doc = fromJsonBorrowed(input, User)
  assert doc[doc.value.login] == "octocat"
  echo toJson(doc)
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

Output: `{"login":"octocat","name":"The Octocat"}`

A JSON `TextSpan` requires plain text. Escapes in that field give
`unsupportedValue`. For text you need to keep, `fromJsonView` with
`TextView` can share the input for plain strings and own decoded escapes.
A single shared view can keep the entire input alive.

The document borrowing API is not yet stable on Nimony 0.6.5.

- Keep the input alive and unchanged, and the document by value.
  Read the model through `doc.value`. Use `doc[part]` only for spans
  from that same document. A span stores an offset and a length.
- Use `seq[TextSpan]` for a list of borrowed strings. The compiler cannot
  track nested borrows behind `seq`, `ref` or `ptr`. Avoid storing
  `openArray` fields there or wrapping read-only accessors in templates.
- For an adapter, `decodeBorrowed(input, d, T)` returns `Borrowed[T, E]`.
  Pass the exact slice consumed by `d` as the first argument. `span`
  checks bounds and `fits` tests a range. `slice` panics outside the
  document. No bounds check can detect a span from another input of
  the same size.

## Reuse a writer buffer

`toJsonInto` replaces the previous document. Consume each result before
writing the next one.

```nim
import sersir, sersir_json
import std/[assertions, syncio]

type Issue {.serialize.} = object
  number: int

var output = newStringOfCap(128)
try:
  toJsonInto(output, Issue(number: 42))
  assert output == """{"number":42}"""
  toJsonInto(output, Issue(number: 43))
  echo output
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

Output: `{"number":43}`

Use `toMsgPackInto(output, value)` with a `var seq[byte]` for MessagePack.
Keep the destination separate from all inputs, including borrowed
documents. A failed write leaves an empty destination and preserves the
structured error. Growth, shared storage or a custom codec can still
allocate. Reuse carries no capacity guarantee.

## Field staging

Sersir holds decoded fields until it can construct the model. A required
field needs no default. An explicit `Opt[T]` represents a nullable value
and may introduce a copy. See [field presence](annotations.md#presence-and-visibility).

| Signature | Use in a codec |
|---|---|
| `x: T` | Read-only input. Nimony 0.6.5 uses this spelling instead of `x: in T`. |
| `var T` | Mutate a reader, writer or accumulator. |
| `out T` | Initialize a fresh destination on every successful path. |
| `sink T` | Transfer a value at its last use. Using it again can force a copy. |
| `lent T` | Borrow a result. Use `pairs` for lent map entries. |
| `openArray[E]` | Accept a slice for one call or return a direct `readonlyView` tied to a stable first argument. |
