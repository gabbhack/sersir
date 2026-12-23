# Sersir

Sersir is a serialization library for [Nimony](https://github.com/nim-lang/nimony).
Define a model once and read or write it in three formats without building an intermediate tree.

**[1.0.0-rc](sersir.nimble)** · [Compatibility](docs/release.md) · [Compiler support](docs/compiler.md)

| Adapter | Best for | Fields |
|---|---|---|
| [JSON](https://github.com/gabbhack/sersir_json) | UTF-8 messages and blocking streams | Named |
| [MessagePack](https://github.com/gabbhack/sersir_msgpack) | Binary messages with native byte strings | Named |
| [Sersir Postcard](https://github.com/gabbhack/sersir_postcard) | Compact messages between peers with the same schema | Positional |

## Install

Use [Pnak](https://nimony.org/tools.html#pnak), bundled with Nimony
(tested on 0.6.5 at `e5cbbd77`, Linux x86-64). In a new project directory:

```sh
echo 'requires "https://github.com/gabbhack/sersir"' >> app.nimble
pnak fetch
```

In an existing project, add the `requires` line to its `.nimble` file instead.
`pnak fetch` adds `deps/sersir/src` to `nimony.paths`. If you already have a
`pnak.nif` lockfile, refresh it with `pnak pin` before fetching.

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

The JSON adapter is separate. From the same project directory:

```sh
git clone --depth 1 https://github.com/gabbhack/sersir_json.git
nimony c -r --path:sersir_json/src example.nim
```

For binary output, import the corresponding adapter and call `toMsgPack(user)`
or `toPostcard(user)`. [See one model in all three formats](tests/integration/positional/reading.nim).
Sersir Postcard does not guarantee wire compatibility with Rust Postcard.

## Model defaults

- Use `{.serde.}` on your type or `deriveSerde(User)` for an existing type. [Choose one per direction](docs/annotations.md).
- Named readers skip unknown keys and reject duplicate known keys. Defaults apply only to missing fields.
- Registering a model in its own module includes private fields. Use `skipped` or `skipPrivate` to exclude them.
- Set finite [decode limits](docs/limits.md) for untrusted input. Use owned data by default; borrowing is experimental.

## Guides

Run `tools/ci.sh docs` with Nimony and open `nimcache/docs/sersir.html` for the API reference.

- [Annotations and hooks](docs/annotations.md) · [Variants and generics](docs/models.md) · [Validation and conversions](docs/conversions.md)
- [Maps and streaming](docs/design.md#collections-and-streaming) · [Ownership and buffer reuse](docs/ownership.md) · [Benchmarks](bench/compile/README.md)
- [Write an adapter](docs/design.md#implement-an-adapter) · [Conformance tests](docs/conformance.md) · [Contributing](CONTRIBUTING.md)
