# Get started

Sersir generates readers and writers from Nimony types. A model can live
in a module that imports only `sersir`. Import an adapter where bytes enter
or leave the application.

## Install

Use [Nimony 0.6.5 at `e5cbbd77`](compiler.md) on Linux x86-64.
Put `nimony` and `pnak` from the same build on `PATH`. Pick the package that
speaks your wire format.

| Package | Use it for | Read | Write |
| --- | --- | --- | --- |
| [sersir_json](https://github.com/gabbhack/sersir_json) | UTF-8 documents and blocking streams | `fromJson` | `toJson` |
| [sersir_msgpack](https://github.com/gabbhack/sersir_msgpack) | Named records, binary payloads and timestamps | `fromMsgPack` | `toMsgPack` |
| [sersir_postcard](https://github.com/gabbhack/sersir_postcard) | Positional records with a shared schema | `fromPostcard` | `toPostcard` |

For the example below, add the following line to your project's `.nimble`
file. Create `app.nimble` if starting in an empty directory.

```nimrod
requires "https://github.com/gabbhack/sersir_json"
```

Run `pnak fetch` in the same directory. The adapter brings in its tested
core revision. To build just the model package, use
`requires "https://github.com/gabbhack/sersir"`. If you already have
a `pnak.nif`, run `pnak pin` before fetching and review the updated lockfile.

When trying the coordinated 1.0 pull requests before merge, use
`requires "https://github.com/gabbhack/sersir_json#release/1.0-work"`.
Keep all adapters on the same [protocol revision](release.md).

## Read a message

Save this program as `reading.nim`. The sensor still sends `sensor`, an older
name for `channel`. The receiving application accepts either spelling and
always emits the new one.

```nim
import std/syncio
import sersir, sersir_json

type Reading {.serde.} = object
  channel {.aliases("sensor").}: uint16
  delta: int16
  label: string

let input = """{"sensor":7,"label":"OK","delta":-2}"""
try:
  let row = fromJson(input, Reading)
  echo toJson(row)
except SerdeFailure as failure:
  let error = diagnostic(failure)
  echo error.path, ": ", error.message
```

Output: `{"channel":7,"delta":-2,"label":"OK"}`

```sh
nimony c -r reading.nim
nimony n -r reading.nim
```

The first command uses the C backend and the second uses native code.
Both read one complete message. Change `7` to `-1` to see the decoder
point to the field that cannot fit in a `uint16`.

## Model defaults

- Put one grouped owner marker on the type. `{.serde.}` generates both
  directions. Use `{.serialize.}` or `{.deserialize.}` for one direction.
  See [registration and visibility](models.md#registration-and-visibility)
  before exporting a model with private fields.
- Named readers skip unknown keys and reject repeated fields, including
  an alias followed by the primary name. Use `denyUnknownFields` to reject
  extra data, or [report its key with a hook](annotations.md#hooks-and-explicit-codecs).
- A bare `Opt[T]` requires a key and accepts a null value. Choose `omitNone`
  for an absent key in a named format, or declare an explicit default.
  Defaults apply only to missing fields.
- Start with owned strings and byte sequences. Set [decode limits](limits.md)
  before accepting external input. Consider [borrowing](ownership.md) only
  while the original buffer remains available.

## Change the format

For a portable model, declare `channel: uint16` without the input alias.
Keep `delta: int16` and `label: string`. The same value
`Reading(channel: 7, delta: -2, label: "OK")` then has three encodings.

| Adapter | Bytes | How to read the first byte |
| --- | ---: | --- |
| JSON | 37 | `7b` opens the object (`{`). |
| MessagePack | 26 | `83` starts a map with three entries. |
| Sersir Postcard | 6 | `03` declares three ordered fields. |

The sizes apply to this exact record. Longer names change the first two
messages. Postcard omits names, so both peers must agree on field order,
types and constructor order. Version stored data outside the payload.
Rust Postcard uses a different format.

Follow the [three-format test](../tests/integration/positional/reading.nim)
to see the exact bytes, [run a complete example](../examples/README.md)
or [write a codec](codecs.md) to choose a different representation for
one field or type.
