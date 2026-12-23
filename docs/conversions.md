# Validation and conversions

Use a typed conversion when the wire type already has a codec. Use a
[codec hook](annotations.md#hooks) when you need the adapter itself.

| Option on a model or field | When it runs | Operation |
|---|---|---|
| `validate(check)` | After reading, before writing | `check(value)` returns no value. Call `reject` to fail. |
| `fromWire(Wire, make)` | Read | Read one `Wire`, then call `make(wire)`. |
| `tryFrom(Wire, make)` | Read | As above, allowing `SerdeFailure`. |
| `into(project)` | Write | Serialize the result of `project(value)`. |
| `tryInto(project)` | Write | As above, allowing `SerdeFailure`. |

`from` is a Nimony keyword. Use `fromWire` for a non-raising conversion.
Name an ordinary one-argument routine. Specialize generic routines explicitly
when necessary. Read conversions accept a consuming input such as
`sink seq[byte]`. Write projections should take a read-only argument so
the caller retains the model. Never retain a view into a temporary value.
Names follow the [model-module lookup rules](annotations.md#hooks).

```nim
import sersir, sersir_json
import std/assertions

type
  Port {.serde(fromWire(int, portFrom), into(portNumber), validate(inRange)).} = object
    number: int
  Endpoint {.serde.} = object
    port: Port
  Config {.serde.} = object
    items: seq[Endpoint]

func portFrom(n: int): Port = Port(number: n)
func portNumber(p: Port): int = p.number
proc inRange(p: Port) {.raises: SerdeFailure.} =
  if p.number < 1 or p.number > 65535: reject(outOfRange, "invalid port")

try:
  let config = fromJson("""{"items":[{"port":443}]}""", Config)
  assert toJson(config) == """{"items":[{"port":443}]}"""
  discard fromJson("""{"items":[{"port":0}]}""", Config)
  assert false
except SerdeFailure as failure:
  let e = diagnostic(failure)
  assert e.kind == outOfRange and e.path == "/items/0/port"
```

- **Input.** Convert each supplied value once. A missing field uses its
  model-typed default, never a conversion. Construct the selected branch,
  check its fields in declaration order, then run model checks base first.
  This includes missing options and excluded inputs with defaults. A missing
  required field or malformed member prevents validation of that record.
  A nested value may already have passed its checks. Validation also runs
  before the adapter checks for trailing data. Keep callbacks free of side
  effects that would need to be rolled back.
- **Output.** Check the model first, then each emitted field immediately
  before projection or serialization. A skipped or inactive field emits
  nothing. Discard a failed writer. A stream can already contain a prefix.
- **Errors.** A field error uses the actual input spelling, the first
  accepted spelling for a missing value, or the emitted key on write.
  A model error names the enclosing value. Transparent wrappers add no key.
  Use `atPath("field")` inside a model check to identify a specific member.
- **Composition.** Choose one operation per direction. A conversion excludes
  codec hooks and skips in that direction. A whole-model conversion replaces
  the record codec in its direction. Keep field annotations and layout options
  on the wire model. Use a model validator for invariants on the domain value.
  A validated or converted model cannot be flattened.
- **Recursion.** Use an acyclic chain of wire types. A model or its
  transparent field cannot convert to the enclosing type, even inside
  `Opt`. On JSON and MessagePack a present option can leave the cursor in
  place. A subtype with a distinct codec is valid. As with custom codecs,
  avoid indirect cycles through other models or callbacks.

See the [conversion examples](../tests/tconvert.nim) and [cleanup tests](../tests/tconversioncleanup.nim).
