# Sersir

Typed serialization for **Nimony 0.6.5**. Models describe values. Adapters
choose bytes. No built-in wire format, runtime type registry or required tree.

```nim
import sersir/derive

serde:
  type User* {.renameAll(SnakeCase), skipPrivate.} = object
    firstName* {.aliases("name", SnakeCase).}: string
    visits* {.defaultValue.}: uint32
    internal: string
```

Use `import sersir` and `deriveSerde(User)` for a flat, defaultable object
without annotations. It includes **all** fields and rejects unknown keys.
`serde:` invokes the optional NIF plugin; it skips unknown keys by default.
Neither path imports an adapter. Choose one at the call site:

- [sersir_json](https://github.com/gabbhack/sersir_json): JSON and stream I/O.
- [sersir_msgpack](https://github.com/gabbhack/sersir_msgpack): MessagePack,
  native maps, binary payloads, timestamps and borrowed text and bytes.

## Build

Use Nimony 0.6.5 (tested on Linux amd64, revision `e5cbbd77`). Clone the
core and any adapters side by side. Pass `--path:../sersir/src` and the
adapter's `src` directory to Nimony. No build step installs a compiler plugin.

## Try it without an external package

The example uses [Packed](tests/packed.nim), a **test fixture**, not a stable
format. Build with `nimony c -r --path:src --path:tests example.nim`.

```nim
import std/assertions
import sersir
from packed import PackedWriter, reader

type Point = object
  x, y: int
deriveSerde(Point)

var writer = default(PackedWriter)
case encode(writer, Point(x: 2, y: 7))
of Ok(bytes):
  assert bytes == @[2'u8, 7]
  var input = reader(bytes)
  case decode(input, Point)
  of Ok(p): assert p.y == 7
  of Err(e): assert false, e.message
of Err(e): assert false, e.message
```

## Choose an import

| Import | Use |
|---|---|
| `sersir` | Standard codecs, complete messages, flat models, borrowed documents |
| `sersir/derive` | The above plus annotated models, generics, inheritance and sums |
| `sersir/protocol` | Adapter contracts and errors only |
| `sersir/keys` | Match an input slice against generated field names |
| `sersir/series` | Produce or consume sequence items incrementally |
| `sersir/maps` | Opt into `Table[K, V]` for named records or native maps |
| `sersir/conformance` | Test an adapter against protocol 1; test imports only |

Supported values: `bool`, signed and unsigned integers, floats on capable
adapters, `string`, ordinal enums, `Opt`, `seq`, fixed arrays and tuples.
Use `openArray[char]` / `openArray[byte]` for write-only slices. Read into
owned fields, a scoped consumer, or `TextSpan` / `ByteSpan` on a borrowed
document. **Borrowed APIs are experimental** on Nimony 0.6.5.

## Write an adapter

Target [protocol 1](DESIGN.md). Check `SersirProtocolVersion` at compile time.
Use [the conformance suite](docs/conformance.md) with your own reference
bytes. Test the reader and writer independently, then add capability profiles.
The protocol version is neither a package release nor a wire header.

## Verify

```sh
NIMONY=../nimony/bin/nimony tests/check.sh
NIMONY=../nimony/bin/nimony bench/run.sh
```

The matrix runs `check`, C and native (debug/release), plus expected compiler
failures and three deliberately broken readers.
Only this checkout and the compiler are required. No package manager, network
or sibling adapter is used. Benchmarks report medians and allocation counts;
see [measurement notes](docs/ownership.md#measurements).

[Protocol](DESIGN.md) · [Models](docs/models.md) · [Annotations](docs/annotations.md) ·
[Ownership](docs/ownership.md) · [Compiler findings](docs/nimony-borrows.md) ·
[Adapter tests](docs/conformance.md)
