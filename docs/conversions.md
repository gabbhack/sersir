# Validation and conversions

Use `via(W)` when the wire representation `W` already has a codec. Use an
explicit [`with(C)` codec](annotations.md#hooks-and-explicit-codecs) when you
need the adapter itself. See [Write a codec](codecs.md) for a worked example.

`via(W)` calls `toWire(x, W): W` before writing and `fromWire(w, T): T` after
reading, where the second argument is `typedesc`. Pure `func`, non-raising
`proc`, and `{.raises: SerdeFailure.}` are accepted; wider effects are rejected
at compile time. Only the active direction is required (`{.serialize(via(W)).}`
never looks up `fromWire`, and `{.deserialize(via(W)).}` never looks up
`toWire`). Use `validate(check)` for checks that do not change the
representation. See the [declarations](../src/sersir/plugin/markers.nim).

`fromWire` accepts a normal or `sink W` parameter to take ownership of the
freshly decoded wire value. `toWire` accepts a normal or `sink T` parameter
without moving out of the caller's borrowed model. Never retain a view into a
temporary value.

For cross-module conversions, export the conversion functions and wire
types from the model module. The binder knows `system` and `std/opt`, so
`via(Opt[int])` works without re-exporting `Opt`. For
`via(Table[string, int])`, re-export `Table` from the model module and
import `sersir/maps` where you encode or decode. The client can import
[just the model](../tests/ts23selective.nim).

```nim
import sersir, sersir_json
import std/assertions

type
  Port {.serde(via(int), validate(inRange)).} = object
    number: int
  Endpoint {.serde.} = object
    port: Port
  Config {.serde.} = object
    items: seq[Endpoint]

func fromWire(n: int; t: typedesc[Port]): Port = Port(number: n)
func toWire(p: Port; w: typedesc[int]): int = p.number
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
  model-typed default, never `fromWire`. Check the selected branch's active
  input fields (including defaults) in declaration order. Construct the record,
  then run model checks base first. A missing required field
  or malformed member prevents validation of that record. Stop on the first
  failure with no subsequent validator calls.
- **Output.** Check the model first (before omission conditions), then each
  emitted field immediately before writing. A skipped, omitted, or inactive
  field is neither validated nor written. Discard a failed writer.
- **Errors.** A field error uses the actual input spelling, the canonical
  spelling for a missing value, or the emitted key on write. A model error
  names the enclosing value. Transparent wrappers add no key. Use
  `atPath("field")` inside a model check to identify a specific member.
- **Composition.** Choose one node strategy per slot (`record`/`sum`,
  `transparent`, `with(C)`, `via(W)`, or `flatten`). Whole-model `with(C)` or
  `via(W)` replaces the record codec and excludes record options and field
  annotations. A validated, converted, or custom-codec model cannot be
  flattened.
- **Recursion.** Sersir checks `via` cycles separately for reading and writing.
  A type marked only for writing ends a read chain at its manual reader,
  and vice versa. Cycles such as `A -> via(B) -> via(A)`, including cycles
  through `Opt` or `transparent`, are rejected at compile time. For
  `transparent -> Opt[Chain] -> Chain`, adapters whose `readPresence` does not
  guarantee cursor advancement reject non-progressing cycles before recursion;
  adapters with framed presence flags (such as Postcard) allow finite chains.

See the [conversion examples](../tests/tconvert.nim) and [cleanup tests](../tests/tconversioncleanup.nim).
