# Write a codec

A codec tells Sersir how to read or write **one value**. A JSON adapter can
call the same codec at the root of a document, in a record field or for each
element of a sequence. The enclosing record handles its keys and the adapter
handles punctuation.

| What the application needs | Use | Example |
|---|---|---|
| An object with named fields | `{.serde.}` | [Order](../examples/orders.nim) |
| A wrapper that travels as its single field | `{.serde(transparent).}` | [Order ID](../examples/orders.nim) |
| A conversion to a type that already has a codec | `via(W)` | [Seconds and milliseconds](../examples/retry_policy.nim) |
| A different codec for one field | `with(C)` | [A legacy yes/no flag](../examples/legacy_flag.nim) |
| A reusable codec for your own type | `serialize` and `deserialize` overloads | [Booking windows](../examples/booking.nim) |

## 1. Start with the wire value

Suppose an order ID travels as a string and the application wraps it in an
object. Use `transparent` to delegate to the string codec. Add `validate` to
enforce the same rule on input and output.

```nim
import sersir, sersir_json
import std/assertions

type OrderId {.serde(transparent).} = object
  code {.validate(nonEmpty).}: string

proc nonEmpty(code: string) {.raises: SerdeFailure.} =
  if code.len == 0: reject(invalidValue, "empty order ID")

try:
  let id = fromJson("\"A17\"", OrderId)
  assert id.code == "A17" and toJson(id) == "\"A17\""
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

For a change of units, use `via(int)`. The reader decodes an integer and
calls `fromWire(seconds, Delay)`. The writer calls `toWire(delay, int)` and
encodes the returned integer. The [retry policy](../examples/retry_policy.nim)
checks the range before multiplying and rejects fractional seconds on write
to avoid losing precision.

## 2. Define a pair of overloads

For a distinct product code, give the type its own codec. Pass the adapter
as `var` so every call advances the same cursor. The reader takes a
`typedesc` to select the result type. Delegate to the string codec in both
directions.

```nim
import sersir, sersir_json
import std/assertions

type Sku* = distinct string

proc checkCode(code: string) {.raises: SerdeFailure.} =
  if code.len == 0: reject(invalidValue, "empty product code")

proc serialize*[S: Serializer](s: var S; sku: Sku) {.raises: SerdeFailure.} =
  checkCode(string(sku))
  serialize(s, string(sku))

proc deserialize*[D: Deserializer](d: var D; t: typedesc[Sku]): Sku {.raises: SerdeFailure.} =
  let code = deserialize(d, string)
  checkCode(code)
  Sku(code)

type Line {.serde.} = object
  sku: Sku
  count: int

let input = """[{"sku":"P42","count":3}]"""
try:
  let lines = fromJson(input, seq[Line])
  assert string(lines[0].sku) == "P42" and lines[0].count == 3
  assert toJson(lines) == input
except SerdeFailure as failure:
  panic diagnostic(failure).message

try:
  discard fromJson("""[{"sku":"P42","count":3},{"sku":"","count":1}]""", seq[Line])
  panic "expected an empty product code to fail"
except SerdeFailure as failure:
  let e = diagnostic(failure)
  assert e.kind == invalidValue and e.path == "/1/sku"
```

The generated `Line` codec handles the key `sku` and calls the overload for
`Sku`. The string codec consumes just the product code, leaving `count`
for the next field. Calling `serialize(s, sku)` here would call the same
overload recursively.

## 3. Choose where the codec applies

- **A type.** Put the overloads beside the type and export them with `*`.
  A module containing only manual codecs can import `sersir/core`. Import
  `sersir` where you declare or use generated models. The overloads above
  give `Sku` its codec without a marker or a registration call.
- **A field.** In the [preferences example](../examples/legacy_flag.nim),
  `paperInvoice {.with(YesNo).}: bool` uses strings while `emailAlerts`
  stays a boolean. Declare `YesNo` as an empty object type and add a third
  parameter `tag: typedesc[YesNo]` to both overloads. Sersir calls
  `serialize(s, enabled, YesNo)` and `deserialize(d, bool, YesNo)`.
- **A shared module.** Export the hooks and types used by the model. Re-export
  a codec tag or wire type imported from another module. If `inventory.nim`
  exports `Item`, a client can use `from inventory import Item` alongside
  `import sersir, sersir_json`.
  For a type owned by a dependency, attach a field codec or declare a local
  wrapper. See [registration and visibility](models.md#registration-and-visibility).

## 4. Compose values and report errors

The [booking example](../examples/booking.nim) encodes a time window by
calling `serialize(s, (startMinute, endMinute))`. The tuple codec writes
one array and checks its length on read. The surrounding native sum selects
`Reserve` or `Cancel` and handles the tag and payload.

When an end time precedes the start, the window codec calls `reject` inside
`atPath("1")`. Each enclosing codec adds its own segment, producing
`/Reserve/window/1`. Pass one unescaped key or index to `atPath`. Propagate
nested failures so the caller receives the original path and kind.

Catch `SerdeFailure` at the message boundary and use `diagnostic(failure)`.
Branch on `kind`, show `path` and `message` to the caller, and discard the
failed reader or writer. Reserve `fromJson`, `toJson`, `decode`, `encode`,
`finishRead` and `finishWrite` for complete messages. A nested codec leaves
the document open for its caller.

See [validation order and conversions](conversions.md), [field hooks](annotations.md#hooks-and-explicit-codecs)
and [how to implement a format adapter](design.md#implement-an-adapter).
