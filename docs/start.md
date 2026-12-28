# Get started

Pick the formats you need, then try the cache from the cover or
read a list of issues. Both programs run offline.

## Install

Set up [Nimony and Pnak](compiler.md). Create `app.nimble` in an empty
directory. The issue cache uses JSON and MessagePack together. For a
single format, keep just its line.

```nimrod
requires "https://github.com/gabbhack/sersir_json"
requires "https://github.com/gabbhack/sersir_msgpack"
```

For the Postcard device examples, use this dependency instead.

```nimrod
requires "https://github.com/gabbhack/sersir_postcard"
```

The adapters install their shared core. For a project that only declares
models or implements its own format, use `requires "https://github.com/gabbhack/sersir"`.

Save the program you want to run as `example.nim` in the same directory.

```sh
pnak fetch
nimony c -r example.nim
```

## Try the cache

Download [issue_cache.nim](../examples/issue_cache.nim). Change one field
in the saved [GitHub response](https://docs.github.com/en/rest/issues/issues#get-an-issue)
and run it again.

| Change in `reply` | What to look for |
| --- | --- |
| Add `"queue": "design"` | The supplied queue replaces the `"triage"` default. |
| Replace `null` with `"2026-04-14T09:30:00Z"` | The output includes `closed_at`. |
| Add `"issue_number": 43` alongside `"number": 42` | The reader rejects two names for the same field. |

See [names and aliases](annotations.md#names) and
[missing fields](annotations.md#presence-and-visibility) for the rules.

## Read a page of issues

For a JSON-only project, read an array directly into `seq[Issue]`.
Print the number of each open issue.

```nim
import std/syncio
import sersir, sersir_json

type Issue {.deserialize.} = object
  number: int
  state: string

let page = """[
  {"number":42, "state":"open", "title":"Fix search"},
  {"number":43, "state":"closed"}
]"""
try:
  for issue in fromJson(page, seq[Issue]):
    if issue.state == "open":
      echo "#", issue.number
except SerdeFailure as failure:
  echo diagnostic(failure).message
```

Output: `#42`

[Read a nested author](models.md) or
[prepare an update request](../examples/README.md#prepare-an-issue-update).
For external input, [set decode limits](limits.md#bound-a-decode).
