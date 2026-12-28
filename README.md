<h1 align="center">
  <img src="assets/logo.svg" width="112" height="112" alt=""><br>
  Sersir
</h1>

<p align="center">Typed serialization for Nimony. Define a model once and read or write it in three formats.</p>
<p align="center">
  <a href="docs/start.md">Get started</a> ·
  <a href="examples/README.md">Examples</a> ·
  <a href="https://gabbhack.github.io/sersir/">Documentation</a> ·
  <a href="https://gabbhack.github.io/sersir/reference/">API</a> ·
  <a href="llms.txt">llms.txt</a>
</p>

## Rename a GitHub issue

Read an issue and prepare an update that changes only its title.

```nim
import std/syncio
import sersir, sersir_json

type IssueTitle {.serde.} = object
  title: string

let data = """{
  "number": 42, "title": "Fix search"
}"""
try:
  var edit = fromJson(data, IssueTitle)
  edit.title = "[Docs] " & edit.title
  echo toJson(edit)
except SerdeFailure as failure:
  echo diagnostic(failure).message
```

Output: `{"title":"[Docs] Fix search"}`

## Install

With [Nimony 0.6.5 and Pnak](docs/compiler.md) on Linux x86-64, run the
following in an empty directory to try the 1.0 release candidate. The JSON
package installs Sersir for you.

```sh
echo 'requires "https://github.com/gabbhack/sersir_json#release/1.0-work"' >> app.nimble
pnak fetch
```

Once 1.0 reaches `main`, use this in a fresh project instead.

```sh
echo 'requires "https://github.com/gabbhack/sersir_json"' >> app.nimble
pnak fetch
```

Save the program as `example.nim` and run `nimony c -r example.nim`.
For an existing project, follow the [installation guide](docs/start.md#install).

## Choose a format

| Format | Choose it for | Record layout |
| --- | --- | --- |
| [JSON](https://github.com/gabbhack/sersir_json) | Web APIs, configuration files and streams | Named fields in UTF-8 |
| [MessagePack](https://github.com/gabbhack/sersir_msgpack) | Binary messages that keep field names | Maps with native binary values |
| [Sersir Postcard](https://github.com/gabbhack/sersir_postcard) | Compact records between peers with the same schema | Fields in declaration order |

## Learn by example

- [Read nested records](docs/models.md) · [Rename a key](docs/annotations.md) · [Validate a value](docs/conversions.md)
- [Write a codec](docs/codecs.md) · [Build a format reader and writer](docs/adapters.md)
- [Handle errors](docs/limits.md) · [Reuse a buffer](docs/ownership.md) · [Migrate to 1.0](docs/release.md)

[1.0.0-rc.1](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [MIT](LICENSE)
