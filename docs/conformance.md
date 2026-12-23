# Adapter conformance · Protocol 2

Import `sersir/conformance` **in a test, not the adapter**. This opt-in module
uses ordinary model registration and public calls. No wire format or test
framework is required.
It re-exports core and table codecs. No checkout of `sersir/tests` is needed.

Supply generic functions or thin templates that propagate `SerdeFailure`:

- `write(x)` → `Wire`. Use an equality-comparable `Wire`.
  For a streaming writer, return the collected output, not a byte count.
- `read(wire, T)` → `T`. Use a fresh cursor each time.
  Include `finishRead`: a second value must not disappear.

Keep independent fixtures in the adapter repository. Never produce the
expected bytes with the writer under test. The tests stop on the first failure
with `sersir/<case>: ...` and exit nonzero, even under `-d:noAssertions`.

## Minimal integration

This runnable example uses the core's [positional fixture](../tests/packed.nim)
only to illustrate the wrappers. Use `--path:src --path:tests` in this checkout.
Replace `pack`, `unpack` and the reference bytes with your format's equivalents.

```nim
import sersir
import sersir/conformance
from packed import PackedWriter, PackedReader, reader

proc pack[T: Serializable[PackedWriter]](x: T): seq[byte] {.untyped, raises: SerdeFailure.} =
  var s = default(PackedWriter)
  result = encode(s, x)

proc unpack[T: Deserializable[PackedReader]](input: openArray[byte]; t: typedesc[T]): T {.untyped, raises: SerdeFailure.} =
  var d = reader(input)
  result = decode(d, T)

let sample = @[1'u8, 2, 65, 10, 3, 1, 7, 0, 1, 11, 0]
checkWriter(pack, sample)
checkReader(unpack, sample, [1'u8], [1'u8, 0], [1'u8, 2, 1, 128])
checkRoundTrips(pack, unpack)
```

## Baseline fixtures

Use declaration order for `sample`, including on a named reader. This checks
ordinal, name, field count, empty and nonempty sequence boundaries, option
presence and consumption of exactly one child per successful framing call.
For writers with multiple legal representations, pick the deterministic
settings used for this test. Reader and writer fixtures may differ.

| Field | Type | Value |
|---|---|---|
| `ok` | `bool` | `true` |
| `text` | `string` | ASCII `A` then LF (two bytes) |
| `items` | `seq[Opt[int]]` | present 7, absent, present 11 |
| `empty` | `seq[int]` | no elements |

- `checkWriter(write, expected)` compares the sample and checks a deliberate
  `invalidValue` from an item codec at `/0`.
- `checkReader(read, sample, truncated, trailing, overflow)` reads the sample
  directly via the [protocol](../DESIGN.md), then checks these inputs:

| Input | Decode as | Expected failure |
|---|---|---|
| Unfinished nonempty integer sequence | `seq[int]` | `invalidSyntax`; path depends on detection point |
| Complete `true` followed by extra input | `bool` | `trailingData` at the root |
| `[[1, 128]]` | `seq[seq[int8]]` | `outOfRange` at `/0/1` |

`checkRoundTrips(write, read)` supplements independent references with false,
a small unsigned integer, UTF-8 with NUL and escapes, octets, nested sequences
and a tuple. Run the two directions separately for one-way adapters.

## Optional profiles

Arguments below describe logical messages, not a required text syntax. Only
call a profile if the adapter supports the corresponding operation. Selected
checks never silently skip an unavailable capability.

| Call | Reference inputs in argument order |
|---|---|
| `checkNamedReader(read, reordered, duplicate, missing, unknown)` | `{b:2, a:1}`, `{a:1, a:2}`, `{a:1}`, `{"a/~":1}`. Use a strict model for the unknown-key check. Expect name lookup and errors at `/a`, `/b`, `/a~1~0` respectively. |
| `checkSkip(read, nested)` | `{extra: <nested child>, a:1}` in this order. Both registration forms skip the child and read `a`; the known schema width is one. |
| `checkFieldLookup(read, input)` | `{b:2, "a/~":1}`. `nextKnownField` must return spelling index 1 for `[a,b,z]`, the unknown name, then `NoField`. |
| `checkMapWriter(write, expected)` | One native pair: integer `5` → sequence `[1,2]`. |
| `checkMapReader(read, one, duplicate)` | The same pair; then two pairs with key `5` and empty sequence values. Expect `duplicateField` at `/1/key`. |
| `checkBytesWriter(write, expected)` / `checkBytesReader(read, input)` | Bytes `00 80 ff`, using the format's chosen byte representation. |
| `checkNumbers(write, read)` | Signed minimum, unsigned maximum, two finite float widths and two checked range failures. |

See the [named and positional tests](../tests/tconformance.nim) and
[map framing](../tests/tmaps.nim). Supplement these probes with your own
limits, malformed inputs, ownership tests and cross-implementation fixtures.
Passing a profile does not certify every encoding or prove memory safety.

## Schema-driven messages

The [Sersir Postcard adapter](https://github.com/gabbhack/sersir_postcard)
omits field names and represents records by width and ordered fields.
Its conformance suite uses independent vectors for both signednesses.
The same byte `01` means signed −1 or unsigned 1, so a cross-signedness
probe cannot infer the producer's type. Changing field order or type can
silently change a message. Version these schemas outside the payload.

The [integration fixture](../tests/integration/positional/reading.nim)
reads the same model from JSON, MessagePack and positional bytes. It
writes across formats, reuses a borrowed span and checks conversion
errors, field paths and rejection of named-only layouts.

## Verification

See [Contributing](../CONTRIBUTING.md#verification) for the core and adapter
commands, including executable examples and MessagePack interoperability.

CI checks pinned revisions on pull requests and pushes to `main`. Daily and
manual workflows report development-compiler failures separately and run
pinned benchmark smoke tests. Only the exact compiler build is cached. The
[integration job](../.github/workflows/ci.yml) checks out public adapters
with read-only permissions. It needs no repository secret and does not
persist credentials. Never use `pull_request_target` for these tests.

Refresh pins with each coordinated change. First commit
adapter code and tests. Pin those full commit SHAs in the core integration
job, then pin the tested core commit in each adapter workflow. Only CI
files may differ from a pinned test tree. After a squash merge, refresh
pins to reachable commits on `main` and rerun integration.
