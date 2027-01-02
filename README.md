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

<!-- cover -->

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

<!-- cover -->

`aliases` accepts GitHub's `number`. `renameAll` writes `issueNumber` as
`issue_number`. A missing queue defaults to `"triage"`, and `omitNone`
leaves out the null closing date. The model ignores `state`.

## Install

On Linux x86-64, install the pinned Nimony 0.6.5 and Pnak from the root
of a Sersir checkout in Bash. See the [compiler setup guide](docs/compiler.md)
for prerequisites and cloning instructions.

```bash
source tools/nimony.sh pinned
export PATH="${NIMONY%/*}:$PATH"
```

In the same shell, move to an empty project directory and install the two
adapters. They share the same Sersir core.

```sh
echo 'requires "https://github.com/gabbhack/sersir_json"' >> app.nimble
echo 'requires "https://github.com/gabbhack/sersir_msgpack"' >> app.nimble
pnak fetch
```

Save [the program](examples/issue_cache.nim) as `example.nim` and run `nimony c -r example.nim`.
[Try a closed issue](docs/start.md#try-the-cache) or
[prepare a title update](examples/github_issue.nim).

## Format adapters

[JSON](https://github.com/gabbhack/sersir_json) ·
[MessagePack](https://github.com/gabbhack/sersir_msgpack) ·
[Sersir Postcard](https://github.com/gabbhack/sersir_postcard) ·
[Compare formats](https://gabbhack.github.io/sersir/#choose-a-format)

## Learn by example

- [Read nested records](docs/models.md) · [Rename a key](docs/annotations.md) · [Validate a value](docs/conversions.md)
- [Explore the architecture](docs/architecture.md) · [Write a codec](docs/codecs.md) · [Build a format reader and writer](docs/adapters.md)
- [Handle errors](docs/limits.md) · [Reuse a buffer](docs/ownership.md)

[1.0.0-rc.3](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [MIT](LICENSE)
