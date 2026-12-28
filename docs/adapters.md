# Write a format adapter

Turn a bus route into text, then read it back. A `Serializer` writes
tokens. A `Deserializer` recognizes them. See [where an adapter fits](architecture.md#adapter).

## 1. Run a small adapter

Save [words.nim](../examples/words.nim) next to `route.nim` in a
[project with Sersir installed](start.md#install). Only the core library
is required. Run `nimony c -r route.nim`.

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

Braces enclose a record and brackets enclose a list. A colon starts a
key or string. Whitespace separates tokens. To build `words.nim` yourself,
start a fresh file with these imports and add the blocks in sections 2 and 3.

```nimrod
import std/[parseutils, strutils]
import sersir/protocol

when SersirProtocolVersion != 4:
  {.error: "This adapter requires Sersir Protocol 4".}
```

## 2. Write the serializer

Store one token at a time. Reject spaces inside a string because the
reader would split it. An empty string becomes a single `:`.

```nimrod
type WordWriter* = object
  tokens: seq[string]
  pendingSome: bool

proc emit(s: var WordWriter; token: string) =
  s.tokens.add(token)
  s.pendingSome = false

proc writeBool*(s: var WordWriter; x: bool) = s.emit($x)
proc writeInt*(s: var WordWriter; x: int64) = s.emit($x)

proc writeString*(s: var WordWriter; x: string) {.raises: SerdeFailure.} =
  for c in x:
    if c in Whitespace: reject(unsupportedValue, "strings cannot contain whitespace")
  s.emit(":" & x)
```

A missing optional value becomes `null`. A present value gets no prefix.
Reject `some(none)` because it would decode as `none`.

```nimrod
proc writePresence*(s: var WordWriter; present: bool) {.raises: SerdeFailure.} =
  if present: s.pendingSome = true
  elif s.pendingSome: reject(unsupportedValue, "some(none) would look like none")
  else: s.emit("null")
```

For `stops`, the record codec calls `writeField`. The sequence codec
opens the list and calls `writeElement` before each string.
`finishWrite` adds the spaces, so `writeElement` has nothing to emit.

```nimrod
proc beginSeq*(s: var WordWriter; count: int) = s.emit("[")
# finishWrite separates every pair of tokens.
proc writeElement*(s: var WordWriter; index: ElementPosition) = discard
proc endSeq*(s: var WordWriter) = s.emit("]")

func recordMode*(s: WordWriter): NamedLayout = NamedLayout()
proc beginRecord*(s: var WordWriter; count: int) = s.emit("{")
proc writeField*(s: var WordWriter; index: RecordPosition; name: string) {.raises: SerdeFailure.} =
  s.writeString(name)

proc endRecord*(s: var WordWriter) = s.emit("}")
proc finishWrite*(s: var WordWriter): string = s.tokens.join(" ")
```

The hooks above implement `NamedSerializer`. Adding `finishWrite` lets
`encode(writer, route)` return a complete string.

## 3. Write the deserializer

Keep the input and cursor together. `peek` looks ahead. `take` consumes
one token and leaves closing delimiters to the container that owns them.

```nimrod
type Words* = object
  tokens: seq[string]
  pos: int

func initWords*(input: string): Words = Words(tokens: input.splitWhitespace())

proc peek(d: Words): string {.raises: SerdeFailure.} =
  if d.pos >= d.tokens.len: reject(invalidSyntax, "unexpected end of input")
  d.tokens[d.pos]

proc take(d: var Words): string {.raises: SerdeFailure.} =
  result = d.peek()
  if result == "}" or result == "]": reject(invalidSyntax, "expected a value")
  inc d.pos
```

Each scalar reader consumes one token. Only `null` advances the cursor
in `readPresence`. For a present value the child still needs its token.

```nimrod
proc readBool*(d: var Words): bool {.raises: SerdeFailure.} =
  case d.take()
  of "true": true
  of "false": false
  else: reject(wrongType, "expected a boolean")

proc readInt*(d: var Words): int64 {.raises: SerdeFailure.} =
  let word = d.take()
  result = 0
  let n = parseBiggestInt(word, result)
  if n == 0: reject(wrongType, "expected an integer")
  if n < 0: reject(outOfRange, "integer overflow")
  if n != word.len: reject(invalidSyntax, "invalid integer")

proc readString*(d: var Words): string {.raises: SerdeFailure.} =
  let word = d.take()
  if word[0] != ':': reject(wrongType, "expected a string")
  word.substr(1)

proc readPresence*(d: var Words): bool {.raises: SerdeFailure.} =
  if d.peek() != "null": return true
  inc d.pos
  false
```

For `[ :Park :Museum ]` the reader has no length prefix. `nextElement`
returns `true` twice, then `false`. Only `closeSeq` consumes the bracket.

```nimrod
proc openSeq*(d: var Words): ContainerSize {.raises: SerdeFailure.} =
  if d.take() != "[": reject(wrongType, "expected a list")
  UnknownCount()

proc nextElement*(d: var Words; index: ElementPosition; count: ContainerSize): bool {.raises: SerdeFailure.} =
  d.peek() != "]"

proc closeSeq*(d: var Words) {.raises: SerdeFailure.} =
  if d.peek() != "]": reject(invalidSyntax, "expected ]")
  inc d.pos
```

Return each key as `ByName` and leave its value for the field codec.
At `}`, return `NameEnd()`. The closing call consumes the brace, and
`finishRead` checks for trailing input.

```nimrod
func recordMode*(d: Words): NamedLayout = NamedLayout()

proc openRecord*(d: var Words) {.raises: SerdeFailure.} =
  if d.take() != "{": reject(wrongType, "expected a record")

proc nextField*(d: var Words; index: RecordPosition; count: int): NamedField {.raises: SerdeFailure.} =
  if d.peek() == "}": return NameEnd()
  if d.peek()[0] != ':': reject(invalidSyntax, "expected a key")
  ByName(name: d.readString())

proc closeRecord*(d: var Words) {.raises: SerdeFailure.} =
  if d.peek() != "}": reject(invalidSyntax, "expected }")
  inc d.pos

proc finishRead*(d: var Words) {.raises: SerdeFailure.} =
  if d.pos != d.tokens.len: reject(trailingData, "extra input after document")
```

That completes `NamedDeserializer` and the document reader. Save
`words.nim` and rerun `route.nim`. For a format without field names,
use [positional records](design.md#implement-an-adapter).

## 4. Add a codec for a stop

A stop name must be nonempty in every format. Put the rule on the type
so the same check runs on read and write. Save this as `stop.nim` next to
`words.nim` and run `nimony c -r stop.nim`.

```nim
import std/syncio
import sersir, words

type Stop* = distinct string

proc checkName(name: string) {.raises: SerdeFailure.} =
  if name.len == 0:
    reject(invalidValue, "empty stop name")

proc serialize*[S: Serializer](s: var S; stop: Stop) {.raises: SerdeFailure.} =
  checkName(string(stop))
  serialize(s, string(stop))

proc deserialize*[D: Deserializer](d: var D; t: typedesc[Stop]): Stop {.raises: SerdeFailure.} =
  let name = deserialize(d, string)
  checkName(name)
  Stop(name)

try:
  var reader = initWords("[ :Park :Museum ]")
  let stops = decode(reader, seq[Stop])
  var writer = WordWriter()
  echo encode(writer, stops)
except SerdeFailure as failure:
  let error = diagnostic(failure)
  echo error.path, " ", error.message
```

Output: `[ :Park :Museum ]`

Change `:Museum` to `:` and the program prints `/1 empty stop name`.
The sequence codec supplies the index. The [custom codec](codecs.md)
handles one value. Only `encode` and `decode` finish a document.

## 5. Connect an existing parser

- **Token stream.** Keep one token of lookahead. Handle separators and
  escapes in the parser. Return decoded keys and strings.
- **Parsed tree.** Keep a stack of parent nodes and child indices. Closing
  a nested container restores its parent. Preserve repeated keys if the
  model must detect duplicates.
- **Writer.** Send tokens to a stream or build a tree and print it in
  `finishWrite`. Use a fresh adapter per document and discard it after
  failure. Data already written to a stream stays there.

## 6. Check errors and round trips

Run `nimony c -r words.nim` on the [complete example](../examples/words.nim).
It checks the output against a fixture, reads it back and verifies errors
in both directions.

| Try this | Expected diagnostic |
| --- | --- |
| Use `-1` for a `uint16` seat | `outOfRange` at `/seats/1` for the second seat |
| Write `"A 3"` as a room label | `unsupportedValue` at `/label` |
| Leave the list open | `invalidSyntax` at `/seats` |
| Append a token after the closing brace | `trailingData` at the root |

The route uses `denyUnknownFields`. To ignore unknown keys, implement
`skipValue` so it validates and consumes one whole value. Otherwise a
required skip fails with `unsupportedValue`. [Bound the input and traversal](limits.md)
before accepting untrusted data. See the [protocol signatures](design.md)
and [conformance suite](conformance.md) for a full adapter.
