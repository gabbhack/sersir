# Write a codec

A codec tells Sersir how to read or write one value. Start with an order
ID that the application stores as an object and sends as a string.

## 1. Start with the wire value

Mark the wrapper as `transparent` to encode it as `"A17"`. Use `validate`
to reject an empty order ID on both input and output.

```nim
import sersir, sersir_json
import std/syncio

type OrderId {.serde(transparent).} = object
  code {.validate(nonEmpty).}: string

proc nonEmpty(code: string) {.raises: SerdeFailure.} =
  if code.len == 0:
    reject(invalidValue, "empty order ID")

try:
  let id = fromJson("\"A17\"", OrderId)
  echo toJson(id)
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

Output: `"A17"`

## 2. Define a pair of overloads

A drawing program uses named color channels. Its JSON files store each
color as an array of three integers. Delegate to `array[3, uint8]` so
Sersir checks both the length and the range of each channel.

```nim
import std/syncio
import sersir, sersir_json

type Color* = object
  red*, green*, blue*: uint8

proc serialize*[S: Serializer](s: var S; color: Color) {.raises: SerdeFailure.} =
  serialize(s, [color.red, color.green, color.blue])

proc deserialize*[D: Deserializer](d: var D; t: typedesc[Color]): Color
    {.raises: SerdeFailure.} =
  let rgb = deserialize(d, array[3, uint8])
  Color(red: rgb[0], green: rgb[1], blue: rgb[2])

type Theme {.serde.} = object
  accent: Color

try:
  var theme = fromJson("""{"accent":[32,64,96]}""", Theme)
  theme.accent.red = 255
  echo toJson(theme)
except SerdeFailure as failure:
  let error = diagnostic(failure)
  echo error.kind, " at ", error.path
```

Output: `{"accent":[255,64,96]}`

Change `64` to `256` to get `outOfRange at /accent/1`. The generated
`Theme` codec supplies the field name. The array codec supplies the index.

Pass the adapter as `var` to advance the same cursor. The reader's
`typedesc[Color]` selects the overload. Calling `serialize(s, color)`
inside that overload would recurse.

## 3. Choose where the codec applies

| What the application needs | Use | Example |
|---|---|---|
| An object with named fields | `{.serde.}` | [Order](../examples/orders.nim) |
| A wrapper that travels as its single field | `{.serde(transparent).}` | [Order ID](../examples/orders.nim) |
| A conversion to a type that already has a codec | [`via(W)`](conversions.md#convert-a-port-to-an-integer) | [Seconds and milliseconds](../examples/retry_policy.nim) |
| A different codec for one field | `with(C)` | [A legacy yes/no flag](../examples/legacy_flag.nim) |
| A reusable codec for your own type | `serialize` and `deserialize` overloads | [Booking windows](../examples/booking.nim) |

Put the overloads beside the type and export them with `*`. A standalone
codec module can import `sersir/core`. Import `sersir` for generated
models. For a type owned by a dependency, declare a local wrapper or
[attach a codec to one field](annotations.md#hooks-and-explicit-codecs).

## 4. Compose values and report errors

The [booking example](../examples/booking.nim) encodes a time window by
calling `serialize(s, (startMinute, endMinute))`. The tuple codec writes
one array and checks its length on read. The surrounding native sum selects
`Reserve` or `Cancel` and handles the tag and payload.

When an end time precedes the start, the window codec calls `reject` inside
`atPath("1")`. Each enclosing codec adds its own segment, producing
`/Reserve/window/1`. Pass one unescaped key or index to `atPath`. Propagate
nested failures so the caller receives the original path and kind.

Leave [document finalization](architecture.md#document) and
[error handling](limits.md#find-the-failing-field) to the caller.
To change how all types are written, [implement a format adapter](adapters.md).
