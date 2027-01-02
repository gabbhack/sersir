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
value. The root path is `""`. In a path segment, `~` becomes `~0` and `/`
becomes `~1`.

| Kind | What happened |
|---|---|
| `invalidSyntax`, `trailingData` | The document is malformed, truncated or followed by extra input. |
| `wrongType`, `invalidValue` | The value has a different type or violates a model rule. |
| `missingField`, `duplicateField`, `unknownField` | A required field is missing, a known key repeats or an unexpected key appears. |
| `outOfRange` | A number is out of range or input exceeds a decode limit. |
| `unsupportedValue` | The adapter cannot represent the value or perform the requested operation. |
| `ioFailure` | The transport failed. |

Discard a failed reader or writer. Earlier stream callbacks and writes
cannot be undone. In a custom codec, [add a path segment](codecs.md#4-compose-values-and-report-errors)
when rejecting part of a value.

## Bound a decode

Limit the input before buffering it. Then pass `limits` to the reader.
For untrusted messages, `UntrustedDecodeLimits` allows 32 open containers,
4,096 items per container and 16,384 items in total. It caps each decoded
string (including a key) at 64 KiB, each binary payload at 256 KiB and the
entire input at 1 MiB. This preset is opt-in. The defaults are unchanged.

Copy the preset to tighten individual limits for your schema. Here the
string limit also covers `body`, even though the model skips that field.

```nim
import sersir, sersir_json
import std/syncio

type Issue {.deserialize.} = object
  number: int

var policy = UntrustedDecodeLimits
policy.maxStringBytes = 8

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

### Size a policy for an issue update

Find the smallest limits that admit this exact JSON document.

```json
{"labels":["ui","bug"],"assignees":[]}
```

| Setting | Minimum | What determines it |
|---|---:|---|
| `maxDepth` | 2 | One array is open inside the root object at a time. |
| `maxItems` | 2 | Both the object and the longer array have two entries. |
| `maxTotalItems` | 4 | Two fields plus two labels. The empty array adds no elements. |
| `maxStringBytes` | 9 | The longest string is the key `assignees`. |
| `maxBinaryBytes` | 0 | JSON has no native binary payloads. |
| `maxInputBytes` | 38 | The document fits exactly, without a final newline. |

Allow room for longer names, additional fields and whitespace in real
requests. A length-prefixed reader can reject a value before a streaming
reader has seen its last element.

- `DecodeLimits()` and `DefaultDecodeLimits` set depth to 128 and leave
  the other settings at `high(int)`. The three adapters cap depth at 128.
- `DefaultPostcardLimits` caps the total at 1,000,000 items.
  `UntrustedDecodeLimits` sets a lower ceiling for all three adapters.
- Read limits apply to ordinary input, [views and borrowed documents](ownership.md)
  and streams. Budget separately for allocations, retained input and work
  in callbacks. Writers have their own format constraints.
