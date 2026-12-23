# Migrate to 0.4b · Protocol 2

Upgrade core, JSON and MessagePack together. Use the exact adapter commits in
[CI](../.github/workflows/ci.yml) and Nimony `e5cbbd77`. Protocol 2 changes
source code, **not** payloads. Stored messages need no conversion.

Replace `case call` / `of Ok(value)` with `let value = call`. Replace `of Err(e)`
with `except SerdeFailure as failure:` and `let e = diagnostic(failure)`.
Remove fallback `.get(...)` and `.error(...)` calls. An ignored return value
still needs an error handler or a compatible raises declaration. Sersir no
longer exports `Result`, `Ok` or `Err`. `Opt` still represents absence.

| Call | Direct return |
|---|---|
| `encode`, `toJson`, `toMsgPack` | Adapter output, `string`, `seq[byte]`, respectively |
| `decode`, `fromJson`, `fromJsonView`, `fromMsgPack`, `readJson` | `T` |
| `decodeBorrowed`, `fromJsonBorrowed`, `fromMsgPackBorrowed` | `Borrowed[T, E]` (JSON: `char`; MessagePack: `byte`) |
| `writeJson`, `writeJsonArray` | Bytes written (`int`) |
| `readJsonArray` | Items delivered (`int`) |

`sersir_json`, `sersir_json/io` and `sersir_msgpack` export `SerdeFailure`,
`SerdeError` and `diagnostic`, not the `ErrorKind` names. To compare
`diagnostic(failure).kind == trailingData`, also `import sersir/protocol`
or `import sersir`.

## Propagate, then recover

The example uses the core's [test format](../tests/packed.nim) (`--path:tests`).
The same handler works for both adapters. Catch only where you can recover.

```nim
import sersir, std/assertions
from packed import reader

proc numbers(input: openArray[byte]): seq[int8] {.raises: SerdeFailure.} =
  var d = reader(input)
  result = decode(d, seq[int8])

var saved: SerdeError
try:
  discard numbers([2'u8, 1, 200])
  panic "expected overflow"
except SerdeFailure as failure:
  saved = diagnostic(failure)

try:
  assert numbers([1'u8, 7]) == @[7'i8]
except SerdeFailure as failure: panic diagnostic(failure).message
assert saved.kind == outOfRange and saved.path == "/1" and saved.message.len > 0
```

A diagnostic owns its text and RFC 6901 path (`""` at the root). Let a
failure propagate unchanged to keep nested paths. `reject` starts a **new**
failure. Do not retry on a failed cursor. A complete call checks the tail
or finishes the writer before returning. It never returns a partial model.
Stream bytes already sent and callback effects remain. The caller still
owns, flushes and closes the stream.

## Borrowing and adapters

Keep the original buffer stable, first in the argument list, and alive for
all uses of the document. Resolve spans on that document, not another input.
No dummy borrow, copied input or error variant is needed. Retained JSON
views and [read-only slice rules](ownership.md) are unchanged.

Keep single-value codecs, field hooks, events and `finishRead` / `finishWrite`
unchanged. Update complete wrappers and [conformance tests](conformance.md)
to return the output or `T` and declare `{.raises: SerdeFailure.}`. Check
`SersirProtocolVersion == 2` on import at the [adapter boundary](../DESIGN.md#compatibility-boundary).

When implementing an adapter, bind complete-message and series helpers
before supplying arguments. Only the single-value codecs and protocol
operations are [extension points](../DESIGN.md#compatibility-boundary).
