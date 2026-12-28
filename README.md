# Sersir

Sersir is a serialization library for [Nimony](https://github.com/nim-lang/nimony).
Define a model once and read or write it in three formats without building an intermediate tree.

**[1.0.0-rc.1](sersir.nimble)** · [MIT](LICENSE) · [Compatibility](docs/release.md) · [Compiler support](docs/compiler.md)

| Adapter | Best for | Fields |
|---|---|---|
| [JSON](https://github.com/gabbhack/sersir_json) | UTF-8 messages and blocking streams | Named |
| [MessagePack](https://github.com/gabbhack/sersir_msgpack) | Binary messages with native byte strings | Named |
| [Sersir Postcard](https://github.com/gabbhack/sersir_postcard) | Compact messages between peers with the same schema | Positional |

**Protocol 4** is a source change for adapter authors. Upgrade the core and
adapters together; see the [migration guide](docs/release.md#moving-from-protocol-3-to-4).

## Install

Choose an adapter. [Pnak](https://nimony.org/tools.html#pnak) fetches Sersir
with it. For the JSON example, run in a new directory with Nimony 0.6.5
(`e5cbbd77`, Linux x86-64):

```sh
echo 'requires "https://github.com/gabbhack/sersir_json"' >> app.nimble
pnak fetch
```

For the core alone use `requires "https://github.com/gabbhack/sersir"` instead.
In an existing project add the dependency to its `.nimble` file. If you have a
`pnak.nif` lockfile, refresh it with `pnak pin` before `pnak fetch`.

## Try JSON

Save this as `example.nim`. The reader accepts the old key `name` and defaults
missing visits to zero. The writer emits the current field names.

```nim
import std/syncio
import sersir, sersir_json

type User {.serde.} = object
  firstName {.aliases("name").}: string
  visits {.defaultValue: 0.}: int

try:
  let user = fromJson("""{"name":"Ada"}""", User)
  echo toJson(user)
except SerdeFailure as failure:
  let e = diagnostic(failure)
  echo e.path, ": ", e.message
```

Output: `{"firstName":"Ada","visits":0}`

```sh
nimony c -r example.nim
```

For binary output, import the corresponding adapter and call `toMsgPack(user)`
or `toPostcard(user)`. [See one model in all three formats](tests/integration/positional/reading.nim).
Sersir Postcard does not guarantee wire compatibility with Rust Postcard.

## Model defaults

- Put one grouped owner marker (`{.serde(...).}`, `{.serialize(...).}`, or `{.deserialize(...).}`) on the declaring type. For external types, attach a field codec, wrap them in a local nominal type, or write explicit `serialize`/`deserialize` overloads. [See annotations](docs/annotations.md).
- Named readers skip unknown keys and reject duplicate known keys. Defaults apply only to missing fields.
- Bare `Opt[T]` describes a nullable value, not an optional key (D1): the key is still required on input (`null`/`nil` decodes `none`, writing `none` keeps the key) unless `omitNone` (named formats) or an explicit default is set.
- Unexported fields on a public boundary require an explicit owner policy (`included`, `skipped`, or `skipPrivate`).
- Set finite [decode limits](docs/limits.md) for untrusted input. Use owned data by default; borrowing is experimental.

## Guides

Run `tools/ci.sh docs` with Nimony and open `nimcache/docs/sersir.html` for the API reference.

- [Annotations and hooks](docs/annotations.md) · [Variants and generics](docs/models.md) · [Validation and conversions](docs/conversions.md)
- [Maps and streaming](docs/design.md#collections-and-streaming) · [Ownership and buffer reuse](docs/ownership.md) · [Benchmarks](bench/compile/README.md)
- [Write an adapter](docs/design.md#implement-an-adapter) · [Conformance tests](docs/conformance.md) · [Contributing](CONTRIBUTING.md)
