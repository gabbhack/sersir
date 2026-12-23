# Sersir

**1.0 release candidate** · [Compatibility and upgrades](docs/release.md) ·
[Compiler support](docs/compiler.md)

Define a Nimony model once. Read and write it in three separate
adapters without building an intermediate tree.

| Package | Choose it for | Schema on the wire |
|---|---|---|
| [JSON](https://github.com/gabbhack/sersir_json) | UTF-8 messages or blocking streams | Named fields |
| [MessagePack](https://github.com/gabbhack/sersir_msgpack) | Typed binary messages with native bytes | Named fields |
| [Sersir Postcard](https://github.com/gabbhack/sersir_postcard) | Compact binary messages between peers with the same schema | Counted positional fields |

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
try:
  let user = fromJson(input, User)
  echo toJson(user)
except SerdeFailure as failure:
  let e = diagnostic(failure)
  echo e.path, ": ", e.message
```

Output: `{"first_name":"Ada","visits":0}`

Use [Nimony](https://github.com/nim-lang/nimony) 0.6.5 (tested on Linux amd64,
revision `e5cbbd77`). From the directory containing `example.nim`:

```sh
gh repo clone gabbhack/sersir
gh repo clone gabbhack/sersir_json
nimony c -r --path:sersir/src --path:sersir_json/src example.nim
```

Already have the checkouts? Point `--path` at each `src` directory.
For binary data use `sersir_msgpack` with `toMsgPack(user)` or
`sersir_postcard` with `toPostcard(user)`. Sersir Postcard defines its own
dialect. It makes no wire compatibility guarantee with Rust Postcard. See the
[three-format example](tests/integration/positional/reading.nim).

## Register a model

Use a marker on your own type. If you cannot edit the declaration, register
it after the fact. **Choose one form per direction.**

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

- **Named records.** Both forms skip unknown fields by default. To reject
  extras use `{.serde(denyUnknownFields).}` or `{.denyUnknownFields.}` with
  `deriveSerde`. Fields are required unless optional, skipped or given a
  default. Defaults never hide malformed input. Repeating a known field,
  even under another alias, is an error.
- **Positional records.** Sersir Postcard requires the exact active record
  width. Defaults cannot replace absent slots.
- **Private fields.** Registering a model in its own module includes them. Exclude secrets
  with `skipped`, `skipSerializing` or `skipPrivate`. For an imported type,
  register in its own module if the codec needs private access.
- **Limits.** Pass [`DecodeLimits`](docs/limits.md) to bound nested input,
  cumulative items, text, binary payloads and the full message.
- **Errors.** Calls return values directly. Propagate `{.raises: SerdeFailure.}`
  or catch it and use `diagnostic(failure)` for an owned kind, message and
  path (e.g. `/users/2/visits`). No partial model escapes.

Import `sersir` where you define **and** use models. The compiler checks a
schema when you first use that direction. On Nimony 0.6.5 put type options
inside one marker, as in the example above.

Use [transparent wrappers and flat records](docs/annotations.md#transparent-wrappers-and-flat-records)
when `Id(value: 7)` should be just `7`, or `header.id` should be a key
of the enclosing record. Neither operation creates an extra wire level.

## Next steps

See [upgrading to 1.0](docs/release.md#upgrade-a-service) and the
[roadmap](docs/roadmap.md) for compiler and backend support.

| Goal | Start here |
|---|---|
| Rename keys, omit fields, use custom codecs | [Annotations](docs/annotations.md) |
| Model variants, generics and inheritance | [Model layouts](docs/models.md) |
| Validate a model or convert a wire type | [Validation and conversions](docs/conversions.md) |
| Bound untrusted input | [Decode limits](docs/limits.md) |
| Avoid copying text and bytes | [Ownership](docs/ownership.md) |
| Serialize `Table[K,V]` or process arrays item by item | [Maps and series](DESIGN.md#collections-and-streaming) |
| Measure build time, latency and allocations | [Benchmarks](bench/compile/README.md) · [Generated readers](DESIGN.md#generated-readers) |
| Write a format adapter | [Protocol 2](DESIGN.md) · [Conformance tests](docs/conformance.md) |

Built-in codecs cover booleans, integers, floats on capable adapters, strings,
ordinal enums, `Opt`, sequences, arrays and tuples. Borrowed documents are
experimental. Use owned fields unless the input outlives the result.

For local tests, CI and research guidelines see [Contributing](CONTRIBUTING.md).
