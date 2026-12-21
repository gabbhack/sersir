# Sersir

Define a Nimony model once. Read and write it as [JSON](https://github.com/gabbhack/sersir_json)
or [MessagePack](https://github.com/gabbhack/sersir_msgpack) without building an
intermediate tree. The format is a separate package, not part of your model.

## Read and write JSON

Save this as `example.nim`. It accepts an old key, fills in a missing count
and writes the current field names.

```nim
import std/syncio
import sersir, sersir_json

type User {.serde(renameAll(SnakeCase)).} = object
  firstName {.aliases("name", SnakeCase).}: string
  visits {.defaultValue: 0.}: int

let input = """{"name":"Ada"}"""
case fromJson(input, User)
of Ok(user):
  case toJson(user)
  of Ok(text): echo text
  of Err(e): echo e.path, ": ", e.message
of Err(e): echo e.path, ": ", e.message
```

Output: `{"first_name":"Ada","visits":0}`

Use [Nimony](https://github.com/nim-lang/nimony) 0.6.5 (tested on Linux amd64,
revision `e5cbbd77`). From the directory containing `example.nim`:

```sh
gh repo clone gabbhack/sersir
gh repo clone gabbhack/sersir_json
nimony c -r --path:sersir/src --path:sersir_json/src example.nim
```

Already have the checkouts? Point `--path` at each `src` directory. Nimony
builds the NIF plugin on demand. No global installation or runtime registry.
For binary data use `sersir_msgpack` and `toMsgPack(user)` instead.

## Register a model

Use a marker on your own type. If you cannot edit the declaration, register
it after the fact. Both use the same generator. **Choose one per direction.**

| Need | On the type | After the declaration or import |
|---|---|---|
| Write and read | `{.serde.}` | `deriveSerde(User)` |
| Write only | `{.serialize.}` | `deriveSerialize(User)` |
| Read only | `{.deserialize.}` | `deriveDeserialize(User)` |

```nim
import sersir

type
  Point = object
    x, y: int
  Box[T] = object
    item: T

deriveSerde(Point, Box)  # all Box[T]; use Box[int] to select just one
```

- **Unknown keys:** marked readers skip them. Explicit registrations reject
  them. Use `onUnknownKeys` to override either default.
- **Missing fields:** required unless optional, skipped or given a default.
  A default never hides malformed input. Repeated fields are errors.
- **Private fields:** included when registered by their owner. Exclude secrets
  with `skipped`, `skipSerializing` or `skipPrivate`. For an imported type,
  register in its own module if the codec needs private access.
- **Errors:** adapters return `Ok(value)` or `Err(e)`. Inspect `e.kind`,
  `e.message` and `e.path` (e.g. `/users/2/visits`). No partial model escapes.

Import `sersir` where you define **and** use models. The compiler checks a
schema when you first use that direction. On Nimony 0.6.5 put type options
inside one marker, as in the example above.

## Next steps

| Goal | Start here |
|---|---|
| Rename keys, omit fields, use custom codecs | [Annotations](docs/annotations.md) |
| Model variants, generics and inheritance | [Model layouts](docs/models.md) |
| Avoid copying text and bytes | [Ownership](docs/ownership.md) |
| Serialize `Table[K,V]` or process arrays item by item | [Maps and series](DESIGN.md#collections-and-streaming) |
| Write a format adapter | [Protocol 1](DESIGN.md) · [Conformance tests](docs/conformance.md) |

Built-in codecs cover booleans, integers, floats on capable adapters, strings,
ordinal enums, `Opt`, sequences, arrays and tuples. Borrowed documents are
experimental. Use owned fields unless the input outlives the result.

## Development

From the Sersir checkout, with Nimony on `PATH` or `NIMONY` set to its executable:

```sh
tests/check.sh --check-only  # nimony check, including expected failures
tests/check.sh               # also run C and native, debug and release
bench/run.sh                 # release timings and allocation counts
tools/format.sh --check      # verify formatting; --write to apply it
```

Tests use local fixtures, not a network or an adapter checkout. Formatting
uses `nimpretty` from Nim 2.4.4 (override with `NIMPRETTY`). It is not a
Nimony type checker. Run the tests after formatting.
