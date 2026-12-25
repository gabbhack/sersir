# Adapter conformance · Protocol 4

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

proc pack[T: Serializable[PackedWriter]](x: T): seq[byte] {.raises: SerdeFailure.} =
  var s = default(PackedWriter)
  serialize(s, x)
  result = s.finishWrite()

proc unpack[T: Deserializable[PackedReader]](input: openArray[byte]; t: typedesc[T]): T {.raises: SerdeFailure.} =
  var d = reader(input)
  let value = deserialize(d, T)
  d.finishRead()
  result = ensureMove(value)

let sample = @[1'u8, 2, 65, 10, 3, 1, 7, 0, 1, 11, 0]
checkWriter(pack, sample)
checkReader(unpack, sample, [1'u8], [1'u8, 0], [1'u8, 2, 1, 128])
checkRoundTrips(pack, unpack)
```

## Choosing fixtures

See the [source reference](../src/sersir/conformance.nim) for the baseline
fields and exact inputs to each check. Use declaration order for `sample`,
even on a named reader. Pick deterministic writer settings when multiple
encodings are legal. Reader and writer fixtures may differ.

- Start with `checkWriter` and `checkReader` independently. Add
  `checkRoundTrips` when both directions are available.
- For named records add `checkNamedReader`. Use `checkSkip`,
  `checkFieldLookup` and `checkFieldSkip` if the adapter supports skipping and
  `nextMatchedField`.
- Native maps and bytes have independent `checkMapWriter` / `checkMapReader`
  and `checkBytesWriter` / `checkBytesReader` checks. `checkNumbers` requires
  full-width signed and unsigned integers and both float widths.
- For self-describing `KindReader` adapters add `checkKindReader` and
  `checkKindSkip`, plus `checkKindBytes` and `checkKindExtension` when the
  format distinguishes native binary or extension values.

Selected checks never silently skip an unavailable capability. See the
[named and positional tests](../tests/tconformance.nim) and [map framing](../tests/tmaps.nim).
Supplement them with adapter-specific limits, malformed inputs, ownership
tests and cross-implementation fixtures.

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
manual workflows test the development compiler. Run [benchmarks](../bench/compile/README.md)
locally, not on GitHub workers. Only the exact compiler build is cached. The
[integration job](../.github/workflows/ci.yml) checks out public adapters
with read-only permissions. It needs no repository secret and does not
persist credentials. Never use `pull_request_target` for these tests.

Refresh pins with each coordinated change. First commit
adapter code and tests. Pin those full commit SHAs in the core integration
job, then pin the tested core commit in each adapter workflow. Only CI
files may differ from a pinned test tree. After a squash merge, refresh
pins to reachable commits on `main` and rerun integration.
