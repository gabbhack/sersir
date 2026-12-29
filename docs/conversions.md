# Validation and conversions

Use `validate` to check a value, `via` to convert it through another type,
or [`with`](codecs.md) when a codec needs direct access to the adapter.

## Reject an empty title

The validator runs on both reads and writes. The error path uses the
spelling that arrived in the request, even when it was an alias.

```nim
import sersir, sersir_json
import std/syncio

proc requireTitle(title: string) {.raises: SerdeFailure.} =
  if title.len == 0:
    reject(invalidValue, "Expected a title")

type Draft {.serde.} = object
  title {.aliases("subject"), validate(requireTitle).}: string

try:
  discard fromJson("""{"subject":""}""", Draft)
except SerdeFailure as failure:
  let error = diagnostic(failure)
  echo error.path, " ", error.message
```

Output: `/subject Expected a title`

Missing fields use the canonical name. Writes use the emitted key. A
model validator reports the enclosing value. Use `atPath("field")` inside
it to identify a specific member. Transparent wrappers add no path segment.

## Convert a port to an integer

Keep a dedicated `Port` type in the application and send a plain number.
`via(int)` uses the adapter's integer codec.

```nim
import sersir, sersir_json
import std/syncio

type
  Port {.serde(via(int), validate(checkPort)).} = object
    number: int
  Endpoint {.serde.} = object
    port: Port

func fromWire(n: int; t: typedesc[Port]): Port = Port(number: n)
func toWire(port: Port; t: typedesc[int]): int = port.number

proc checkPort(port: Port) {.raises: SerdeFailure.} =
  if port.number < 1 or port.number > 65535:
    reject(outOfRange, "Expected a port from 1 to 65535")

try:
  let endpoint = fromJson("""{"port":443}""", Endpoint)
  echo toJson(endpoint)
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

Output: `{"port":443}`

Apply `via(W)` on one field or the whole type. For example, the
[retry policy](../examples/retry_policy.nim) converts just one field
between seconds and milliseconds.

| Direction | Conversion | Ownership |
|---|---|---|
| Read | `fromWire(w, T): T` | `w: W` or `w: sink W` can take the freshly decoded value. |
| Write | `toWire(value, W): W` | `value: T` or `value: sink T` leaves the caller's model intact. |

Use a `func`, a non-raising `proc` or a `proc` raising `SerdeFailure`.
Never retain a view into a temporary. See [cross-module hooks](annotations.md#hooks-and-explicit-codecs)
for `Opt`, tables and imported types.

## Check a retry delay

The scheduler uses milliseconds. A numeric `Retry-After` header needs
whole seconds. Check the conversion before sending a response so that
1500 ms never turns into a one-second wait.

<!-- nimplay:retry-delay -->

```nim
when defined(nimony):
  import std/syncio

let delayMs = 1500
if delayMs < 0 or delayMs > 86_400_000:
  echo "Retry within one day"
elif delayMs mod 1000 != 0:
  echo "Expected whole seconds"
else:
  echo "Retry-After: ", delayMs div 1000
```

Output: `Expected whole seconds`

[Run in Playground](https://nimplay.eu.org/#b=d2hlbiBkZWZpbmVkKG5pbW9ueSk6CiAgaW1wb3J0IHN0ZC9zeW5jaW8KCmxldCBkZWxheU1zID0gMTUwMAppZiBkZWxheU1zIDwgMCBvciBkZWxheU1zID4gODZfNDAwXzAwMDoKICBlY2hvICJSZXRyeSB3aXRoaW4gb25lIGRheSIKZWxpZiBkZWxheU1zIG1vZCAxMDAwICE9IDA6CiAgZWNobyAiRXhwZWN0ZWQgd2hvbGUgc2Vjb25kcyIKZWxzZToKICBlY2hvICJSZXRyeS1BZnRlcjogIiwgZGVsYXlNcyBkaXYgMTAwMAo&v=nimony-0.6.5)

Try the conversion in NimPlay without installing Sersir. Change
`delayMs` to `2000` and run the program again. You should see `Retry-After: 2`.

<!-- /nimplay:retry-delay -->

The retry policy uses the same checks in `toWire`, where Sersir adds
the field path to errors.

## Validation order

**On read**, convert each supplied value once. A missing field uses its
model-typed default without calling `fromWire`. Check active input fields,
including defaults, in declaration order. Construct the record, then run
its validators base first. Missing required fields or malformed members
prevent these checks for that record.

**On write**, check the model before omission predicates. Validate each
emitted field immediately before writing it. Skipped, omitted and inactive
fields bypass field validation.

Stop at the first failure and discard the failed reader or writer.

## Recursive conversions

Choose one representation per value. A whole-model `via(W)` or `with(C)`
replaces the record codec and excludes record options and field annotations.
A model with a validator, conversion or explicit codec cannot be flattened.

Sersir checks conversion cycles separately for reads and writes. A
write-only type can end a read chain with a manual reader, and vice versa.
Cycles such as `A → via(B) → via(A)` fail at compile time, including
cycles through `Opt` or `transparent`.

A transparent `Chain` wrapping `Opt[Chain]` needs a reader that consumes
a presence flag to continue. JSON and MessagePack accept null but reject
a non-null value with `unsupportedValue` because the same token would
be read again. Sersir Postcard can read finite chains. See
[option framing](design.md#recursive-options).
