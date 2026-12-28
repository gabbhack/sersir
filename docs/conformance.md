# Test a format adapter

Use `sersir/conformance` in your test program. Start with a known record
and check each direction before trying a round trip. This example runs
with [Sersir JSON](start.md#install).

```nim
import std/syncio
import sersir/conformance
import sersir_json

let wire = """{"ok":true,"text":"A\n","items":[7,null,11],"empty":[]}"""
checkWriter(toJson, wire)
checkReader(fromJson, wire, "[1,", "true false", "[[1,128]]")
checkRoundTrips(toJson, fromJson)
echo "Reader and writer passed"
```

Output: `Reader and writer passed`

## Minimal integration

Replace `toJson` and `fromJson` with the public functions for your format.
Use thin templates if you need to supply a stream or configure a cursor.

| Call | What to provide |
| --- | --- |
| `checkWriter(write, expected)` | A `write(value)` that returns the complete output and a hand-written or independent fixture |
| `checkReader(read, sample, truncated, trailing, overflow)` | A `read(input, T)` that validates one document, the baseline record and the three invalid inputs below |
| `checkRoundTrips(write, read)` | Both functions, each using a fresh cursor and propagating `SerdeFailure` |

Use an unfinished integer sequence, `true` followed by extra data and
`[[1,128]]` read as `seq[seq[int8]]`. Expect `invalidSyntax`, `trailingData`
and `outOfRange` at `/0/1`, respectively.

Capture stream contents so the suite can compare values. A byte count alone
cannot identify a wrong field. The first failing check exits with a case
name even under `-d:noAssertions`.

## Choosing fixtures

The [test module](../src/sersir/conformance.nim) defines the model and
expected values. Supply fields in declaration order for a deterministic
writer check. Readers can use a separate equivalent fixture.

| When your adapter supports… | Add these checks |
| --- | --- |
| Named fields | `checkNamedReader` |
| Skipping values or matching keys | `checkSkip`, `checkFieldLookup`, `checkFieldSkip` |
| Map keys of different types | `checkMapWriter` and `checkMapReader` |
| Native binary data | `checkBytesWriter` and `checkBytesReader` |
| Full-width signed and unsigned integers and both float widths | `checkNumbers` |
| Looking ahead at the next kind | `checkKindReader` and `checkKindSkip`, then `checkKindBytes` or `checkKindExtension` when supported |

Add tests for your format's [limits](limits.md#bound-a-decode), malformed
messages and [ownership rules](ownership.md).

## Schema-driven messages

For positional formats like [Sersir Postcard](https://github.com/gabbhack/sersir_postcard),
save separate fixtures for signed and unsigned fields. The same value
`01` represents signed −1 or unsigned 1. A round trip using only the new
model can miss a change in meaning. [Version the schema](release.md#wire-and-data-versioning)
outside the payload.
