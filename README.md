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

## One model, two formats

Cache a GitHub issue as MessagePack and serve it as JSON.

```nim
import std/[opt, syncio]
import sersir, sersir_json, sersir_msgpack

type Ticket {.serde(renameAll(SnakeCase)).} = object
  issueNumber {.aliases("number").}: int
  title: string
  queue {.defaultValue: "triage".}: string
  closedAt {.omitNone.}: Opt[string]

let reply = """{
  "number": 42, "title": "Dark mode",
  "state": "open", "closed_at": null
}"""
try:
  let ticket = fromJson(reply, Ticket)
  let cached = toMsgPack(ticket)
  echo toJson(fromMsgPack(cached, Ticket))
except SerdeFailure as failure:
  echo diagnostic(failure).message
```

Output: `{"issue_number":42,"title":"Dark mode","queue":"triage"}`

`aliases` accepts GitHub's `number`. `renameAll` writes `issueNumber` as
`issue_number`. A missing queue defaults to `"triage"`, and `omitNone`
leaves out the null closing date. The model ignores `state`.

## Install

With [Nimony 0.6.5 and Pnak](docs/compiler.md) on Linux x86-64, run the
following in an empty directory. Both adapters share the same Sersir core.

```sh
echo 'requires "https://github.com/gabbhack/sersir_json"' >> app.nimble
echo 'requires "https://github.com/gabbhack/sersir_msgpack"' >> app.nimble
pnak fetch
```

Save [the program](examples/issue_cache.nim) as `example.nim` and run `nimony c -r example.nim`.
[Try a closed issue](docs/start.md#try-the-cache) or
[prepare a title update](examples/github_issue.nim).

## Choose a format

| Format | Choose it for | Record layout |
| --- | --- | --- |
| [JSON](https://github.com/gabbhack/sersir_json) | Web APIs, configuration files and streams | Named fields in UTF-8 |
| [MessagePack](https://github.com/gabbhack/sersir_msgpack) | Binary messages that keep field names | Maps with native binary values |
| [Sersir Postcard](https://github.com/gabbhack/sersir_postcard) | Compact records between peers with the same schema | Fields in declaration order |

## Learn by example

- [Read nested records](docs/models.md) · [Rename a key](docs/annotations.md) · [Validate a value](docs/conversions.md)
- [Write a codec](docs/codecs.md) · [Build a format reader and writer](docs/adapters.md)
- [Handle errors](docs/limits.md) · [Reuse a buffer](docs/ownership.md)

[1.0.0-rc.1](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [MIT](LICENSE)
