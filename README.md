<h1 align="center">
  <img src="assets/logo.svg" width="112" height="112" alt=""><br>
  Sersir
</h1>

<p align="center">Typed serialization for Nimony. Define a model once and read or write it in three formats.</p>
<p align="center">
  <a href="docs/start.md">Get started</a> ·
  <a href="examples/README.md">Examples</a> ·
  <a href="https://gabbhack.github.io/sersir/">Documentation</a> ·
  <a href="https://gabbhack.github.io/sersir/api/sersir.html">API</a> ·
  <a href="llms.txt">llms.txt</a>
</p>

| Format | Choose it for | Record layout |
| --- | --- | --- |
| [JSON](https://github.com/gabbhack/sersir_json) | Web APIs, configuration files and streams | Named fields in UTF-8 |
| [MessagePack](https://github.com/gabbhack/sersir_msgpack) | Binary messages that keep field names | Maps with native binary values |
| [Sersir Postcard](https://github.com/gabbhack/sersir_postcard) | Compact records between peers with the same schema | Fields in declaration order |

## Install

Choose an adapter. [Pnak](https://nimony.org/tools.html#pnak) installs the matching core with it.
Use [Nimony 0.6.5](https://github.com/nim-lang/nimony/commit/e5cbbd7794d574cfa4be22057ba1f9c851d80b74) on Linux x86-64. In a new directory, run

```sh
echo 'requires "https://github.com/gabbhack/sersir_json"' >> app.nimble
pnak fetch
```

To try the 1.0 candidate before it reaches `main`, append `#release/1.0-work`
to the URL inside the quotes. If the project has a `pnak.nif` lockfile,
refresh it with `pnak pin` before `pnak fetch`.
For a model-only package, [install the core alone](docs/start.md#install).

## Try JSON

Save this as `example.nim` and run `nimony c -r example.nim`.
The reader accepts an old field name and supplies a missing default.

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

## Model defaults

- Declare one `{.serde.}` marker on the type. Set a [visibility policy](docs/annotations.md#presence-and-visibility) for private fields on an exported model.
- Named readers skip unknown keys and reject repeated fields. Defaults apply to missing keys. A bare `Opt[T]` still requires a key. Use `omitNone` in named formats or supply a default to allow absence.
- Start with owned data. Set [decode limits](docs/limits.md) for external input. [Borrowed documents](docs/ownership.md) are experimental.

## Go further

- [Write a codec](docs/codecs.md) · [Annotations](docs/annotations.md) · [Variants](docs/models.md) · [Conversions](docs/conversions.md)
- [Write a format adapter](docs/adapters.md) · [Adapter contract](docs/design.md#implement-an-adapter) · [Conformance tests](docs/conformance.md) · [Contributing](CONTRIBUTING.md)

Upgrade the core and adapters together. See the [Protocol 4 migration guide](docs/release.md#moving-from-protocol-3-to-4).

[1.0.0-rc.1](CHANGELOG.md) · [Compiler support](docs/compiler.md) · [MIT](LICENSE)
