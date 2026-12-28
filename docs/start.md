# Get started

Use a saved [GitHub issue](https://docs.github.com/en/rest/issues/issues#get-an-issue)
to cache a ticket or build an [update request](https://docs.github.com/en/rest/issues/issues#update-an-issue).
Both examples run offline.

## Install

With [Nimony 0.6.5 and Pnak](compiler.md) on Linux x86-64, run the
following in an empty directory. Both adapters share the same Sersir core.

```sh
echo 'requires "https://github.com/gabbhack/sersir_json"' >> app.nimble
echo 'requires "https://github.com/gabbhack/sersir_msgpack"' >> app.nimble
pnak fetch
```

For a JSON-only project, omit `sersir_msgpack`. If your module only
declares models, depend on `sersir` directly.

## Try the cache

Save [the cover example](../examples/issue_cache.nim) as `example.nim`.

```sh
nimony c -r example.nim
```

Output: `{"issue_number":42,"title":"Dark mode","queue":"triage"}`

The same `Ticket` type reads the GitHub response and the MessagePack
cache. Try changing the input and run the program again.

| Change in `reply` | What you get |
| --- | --- |
| Leave `"number": 42` as is | `aliases` reads `number` and `renameAll` writes `issue_number`. |
| Add `"queue": "design"` | The supplied queue replaces the `"triage"` default. |
| Replace `null` with `"2026-04-14T09:30:00Z"` | The output includes `closed_at`. `omitNone` skips a missing or null date. |
| Add `"issue_number": 43` alongside `"number": 42` | The reader rejects two keys for the same field. |

See [field annotations](annotations.md) for the rules. Extra fields
such as `state` are ignored by default.

## Rename an issue

To update only the title, leave the other fields out of the model.
Replace the contents of `example.nim` with this program.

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
record definition. [Version the schema](conformance.md#schema-driven-messages) outside
the payload before changing its layout.
