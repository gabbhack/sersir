# Error handling

## Find the failing field

The second issue has a string where the model expects an integer. Catch
`SerdeFailure` once around the call that reads the message.

```nim
import sersir, sersir_json
import std/syncio

type Issue {.deserialize.} = object
  number: int

let input = """[{"number":42},{"number":"43"}]"""
try:
  discard fromJson(input, seq[Issue])
except SerdeFailure as failure:
  let error = diagnostic(failure)
  echo error.kind, " at ", error.path
```

Output: `wrongType at /1/number`

Branch on `kind`. Use `message` for explanation and `path` to locate the
value. Indices start at zero. The root path is `""`. In a path segment,
`~` becomes `~0` and `/` becomes `~1`.

| Kind | What happened |
|---|---|
| `invalidSyntax`, `trailingData` | The document is malformed, truncated or followed by extra input. |
| `wrongType`, `invalidValue` | The value has a different type or violates a model rule. |
| `missingField`, `duplicateField`, `unknownField` | A required field is missing, a known key repeats or an unexpected key appears. |
| `outOfRange` | A number is out of range or input exceeds a decode limit. |
| `unsupportedValue` | The adapter cannot represent the value or perform the requested operation. |
| `ioFailure` | The transport failed. |

The [booking example](../examples/booking.nim) shows how a custom codec
reports `/Reserve/window/1` with [`atPath`](codecs.md). Discard a failed
reader or writer. Earlier stream callbacks and writes cannot be undone.

## Bound a decode

Limit the input before buffering it. Then pass `limits` to the reader.
The limit below also covers `body`, even though the model skips that field.

```nim
import sersir, sersir_json
import std/syncio

type Issue {.deserialize.} = object
  number: int

let policy = DecodeLimits(
  maxDepth: 4, maxItems: 16, maxTotalItems: 32,
  maxStringBytes: 8, maxBinaryBytes: 256, maxInputBytes: 4096)

let input = """{"number":42,"body":"Fix search"}"""
try:
  discard fromJson(input, Issue, limits = policy)
except SerdeFailure as failure:
  let error = diagnostic(failure)
  echo error.kind, " at ", error.path
```

Output: `outOfRange at /body`

[`DecodeLimits`](../src/sersir/protocol.nim) applies per message. All
bounds are inclusive. Zero permits only zero. Negative settings give
`invalidValue`. Choose limits for your transport and schema.

| Setting | Counts |
|---|---|
| `maxDepth` | Open records, maps and sequences. The root container counts as one. |
| `maxItems` | Fields, map pairs or elements in one container. |
| `maxTotalItems` | Items across all containers. A map pair counts once. |
| `maxStringBytes` | Decoded UTF-8 bytes per string, including each key. |
| `maxBinaryBytes` | Bytes per native binary or extension payload. JSON arrays of bytes use item limits. |
| `maxInputBytes` | The complete input, including framing and whitespace. |

For `{"x":["ab","c"],"y":[]}` the depth is 2, the widest container has
2 items and the total is 4. A length-prefixed reader may reject a value
earlier than a streaming reader. A stream may probe one extra byte to
distinguish the limit from end of input.

- `DecodeLimits()` and `DefaultDecodeLimits` set depth to 128 and leave
  the other settings at `high(int)`. The three adapters cap depth at 128.
- For Sersir Postcard, start from `DefaultPostcardLimits` to retain its
  `maxTotalItems` of 1,000,000. Passing `DecodeLimits()` removes that cap.
- Read limits apply to ordinary input, [views and borrowed documents](ownership.md)
  and streams. Budget separately for allocations, retained input and work
  in callbacks. Writers have their own format constraints.
