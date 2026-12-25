# Sersir 1.0 compatibility guide

This is the release candidate for Sersir 1.0. Use the
[coordinated adapter revisions](../.github/workflows/ci.yml) and
[Nimony 0.6.5 at `e5cbbd77`](compiler.md). The supported target is Linux
x86-64 on C and native, in debug and release, with `atomicArc`, `arc`,
`orc` or `yrc`. The [LLVM suspension](compiler.md#backend-support) remains
in effect.

## Choose a boundary

| Client | Import | Contract |
|---|---|---|
| Application model | `sersir` | [Registration](../README.md#model-defaults), [annotations](annotations.md), [layouts](models.md) and [conversions](conversions.md) |
| Manual codec | `sersir/core` | `serialize` and `deserialize` handle one value. `encode` and `decode` finish one message. |
| Format adapter | `sersir/protocol` | [Protocol 4](design.md#compatibility-boundary), diagnostics and [decode limits](limits.md) |
| Optional capability | `sersir/maps`, `sersir/series`, `sersir/keys` | Native maps, incremental sequences and static key matching |
| Adapter tests | `sersir/conformance` | [Independent reader and writer checks](conformance.md) |

Use the adapter's public import alongside `sersir`. The model module needs
no format imports. Keep `sersir_json/io` for streams and
`sersir_msgpack/value` for applications that explicitly want an owned tree.

| Format | Owned read | Write | Replace a buffer |
|---|---|---|---|
| [JSON](https://github.com/gabbhack/sersir_json) | `fromJson(input, T)` | `toJson(value)` | `toJsonInto(output, value)` |
| [MessagePack](https://github.com/gabbhack/sersir_msgpack) | `fromMsgPack(input, T)` | `toMsgPack(value)` | `toMsgPackInto(output, value)` |
| [Sersir Postcard](https://github.com/gabbhack/sersir_postcard) | `fromPostcard(input, T)` | `toPostcard(value)` | `toPostcardInto(output, value)` |

### Moving from Protocol 3 to 4

Update core and adapter checkouts together. This is a source break, not a
new wire format. Model entry points stay the same. In hand-written adapters:

1. Declare exactly one static `recordMode(adapter): NamedLayout` or
   `recordMode(adapter): PositionalLayout` on both writer and reader. Remove
   the old `namedFields` procedure or `bool` marker.
2. Replace `FieldKey` (`NoField`/`ByName`/`ByIndex`) with `NamedField`
   (`NameEnd`/`ByName`) on `NamedDeserializer` or `PositionalField`
   (`IndexEnd`/`ByIndex`) on `PositionalDeserializer`. Base `Deserializer`
   stays non-parametric without `nextField`.
3. Replace `nextKnownField` / `nextPlannedField` (`KnownKey` / `PlanMatch`)
   with the single optional `nextMatchedField(index, names, expected, plan, canSkip): MatchedField`
   using `matchKey(slice, names, plan)` from `sersir/keys`.
4. Named-only layouts (`tag`/`content`, `untagged`, `omitNone`, `skipSerializeIf`,
   directional skips) are now compile-time specialization errors on positional
   adapters instead of runtime `unsupportedValue`.
5. Check [annotation binding](annotations.md#hooks): keep `defaultValue` to
   bare default, literals, named constants, or simple enum members; use
   `defaultWith(initial[int])` for zero-argument factories.
6. Check `SersirProtocolVersion == 4` and run the [adapter suite](conformance.md).
   Keep wire fixtures for signedness, optional values and native bytes.

### Migrating model declarations to 1.0 (S04)

Sersir 1.0 unifies automatic model derivation on a single grouped owner marker
on the type declaration and removes competing registration APIs:

| Pre-1.0 API | Sersir 1.0 replacement |
|---|---|
| `deriveSerde(Model)` / `deriveSerde(A, B)` | Put `{.serde(...).}` directly on the declaring type |
| `deriveSerialize(Model)` | Put `{.serialize(...).}` directly on the declaring type |
| `deriveDeserialize(Model)` | Put `{.deserialize(...).}` directly on the declaring type |
| `{.serdeOptions(...).}` + `derive*` | Group the options inside `{.serde(...).}`, `{.serialize(...).}`, or `{.deserialize(...).}` |
| External type derivation (`deriveSerde(ForeignType)`) | Use a field codec (`with(C)`), a local nominal wrapper type (`via(W)`), or manual `serialize`/`deserialize` overloads |
| `serializeWith`, `deserializeWith`, `deserWith` | Use `with(C)` (`serialize(s, x, C)` / `deserialize(d, T, C): T`) |
| `fromWire`, `tryFrom`, `into`, `tryInto` pragmas | Use `via(W)` with `toWire(x, W): W` / `fromWire(w, T): T` |
| `onUnknownKeys(report(model, key))` | Use `onUnknownKeys(report(key: string))` |
| `nil` `ref object` | Wrap nullable references in `Opt[T]`; bare `nil` `ref object` fails with `invalidValue` |
| Private fields on exported types | Choose an explicit owner policy: `included`, `skipped`, or `skipPrivate` |

### What stays compatible

- Within 1.x keep the documented owned API source-compatible on the
  supported compiler. Patch releases correct defects. Minor releases can
  add opt-in capabilities and annotations. Breaking public changes require
  a major version and instructions for updating clients. Recompile clients
  together. There is no binary ABI guarantee.
- Protocol 4 has its own version. Existing adapter concepts, events, call
  order and fallback behavior remain valid. A new required event or changed
  meaning requires a protocol bump. The protocol number never appears on
  the wire.
- Catch `SerdeFailure` and branch on `diagnostic(failure).kind`. The
  diagnostic owns its text and RFC 6901 path. The root is `""`. Wording
  and which error is found first in a multiply invalid message can change.
  Never parse the message for control flow.
- For an unchanged supported schema and adapter, keep previously valid
  messages readable under the same budgets. Corrections can reject
  malformed input that an older decoder accepted. Map iteration order and
  equivalent numeric spellings can vary. Keep byte fixtures for protocols
  that require an exact encoding.

The typed NIF plugin, generated symbols, internal modules such as
`sersir/layout` and the representation of adapter cursors can change.
[Document borrowing](ownership.md#borrow-a-document) remains experimental
on this compiler. Use owned data across asynchronous boundaries. A scoped
callback must consume its slice before returning.

## Wire compatibility

Test changes to field names, defaults, layouts and conversions against
independent messages. Named readers can accept alternative spellings with
`aliases`. For positional records, version the schema outside the message:
changing field order or types can silently reinterpret bytes. Sersir Postcard
has its own dialect and requires matching peers.

## Release verification

Run the [package and integration checks](../CONTRIBUTING.md#verification)
on the exact sources to be tagged. Check the [public import](../tests/tpublic.nim)
and [minimal adapter](../tests/tcontract.nim) separately. The
[three-format test](../tests/integration/positional/reading.nim) verifies
that one model can move between named and positional formats without a
format-specific dependency in the core. Review [compiler exceptions](compiler.md)
before changing the pin.

Keep the tested commits reachable when merging coordinated changes.
If merging rewrites a commit, refresh the corresponding workflow pins and
repeat integration. Publish the compatible revisions together and include
the [changelog](../CHANGELOG.md) in the release notes.
