# Get started

Turn a [GitHub issue](https://docs.github.com/en/rest/issues/issues#get-an-issue)
into an [update request](https://docs.github.com/en/rest/issues/issues#update-an-issue).
The example uses a saved response, so you can run it offline.

## Install

With [Nimony 0.6.5 and Pnak](compiler.md) on Linux x86-64, run the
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

In an existing project, edit the requirement in the current `.nimble` file.
If `pnak.nif` already exists, run `pnak pin` before `pnak fetch` and review
the changed lockfile.

For a model-only package, use `sersir` in place of `sersir_json`. Keep
the same version suffix across [formats](#change-the-format).

## Rename an issue

Save the following as `example.nim`. The response includes `number`.
The update needs only `title`, so that's the only field in the model.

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

```sh
nimony c -r example.nim
```

Try replacing `"Fix search"` with `null`. A `string` field requires a
string. [Error handling](limits.md) shows how to report which field failed.

## Use different request and response types

To build the URL as well, read `number` from the response. A separate
`Update` type keeps the request body small. Save this version as
[github_issue.nim](../examples/github_issue.nim).

```nim
import std/syncio
import sersir, sersir_json

type
  Issue {.deserialize.} = object
    number: int
    title: string
  Update {.serialize.} = object
    title: string

let reply = """{"number":42,"title":"Fix search","state":"open"}"""
try:
  let issue = fromJson(reply, Issue)
  let body = toJson(Update(title: "[Docs] " & issue.title))
  echo "PATCH /repos/octocat/Hello-World/issues/", issue.number
  echo body
except SerdeFailure as failure:
  let err = diagnostic(failure)
  panic err.path & ": " & err.message
```

```text
PATCH /repos/octocat/Hello-World/issues/42
{"title":"[Docs] Fix search"}
```

## Model defaults

| What you want | What to declare |
| --- | --- |
| Read and write the same type | `{.serde.}` |
| Read a response or write a request | `{.deserialize.}` or `{.serialize.}` |
| Ignore extra keys in a named record | Declare only the fields you need. Use `denyUnknownFields` to reject extra keys. |
| Accept a missing key | Use `omitNone` in a named record or [supply a default](annotations.md#presence-and-visibility). A bare `Opt[T]` accepts null and still requires the key. |
| Handle an older name | [Declare an alias](annotations.md). Sending both keys fails as a duplicate. |

Keep owned strings and [set limits](limits.md#bound-a-decode) for external input.
Next, [read the issue author's login](models.md) from a nested object.

## Change the format

Choose the package for each project. A module that declares a model
can import just `sersir`.

| Package | Use it for | Read | Write |
| --- | --- | --- | --- |
| [sersir_json](https://github.com/gabbhack/sersir_json) | Web APIs, configuration files and streams | `fromJson` | `toJson` |
| [sersir_msgpack](https://github.com/gabbhack/sersir_msgpack) | Named records, binary data and timestamps | `fromMsgPack` | `toMsgPack` |
| [sersir_postcard](https://github.com/gabbhack/sersir_postcard) | Devices with a shared schema | `fromPostcard` | `toPostcard` |

Postcard relies on field order and types. Both peers must agree on the
record definition. [Version stored records](release.md#wire-and-data-versioning)
before changing their layout.
