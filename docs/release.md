# Sersir 1.0 compatibility guide

This is the release candidate for Sersir 1.0. Use the
[coordinated adapter revisions](../.github/workflows/ci.yml) and
[Nimony 0.6.5 at `e5cbbd77`](compiler.md). The supported target is Linux
x86-64 on C and native, in debug and release, with `atomicArc`, `arc`,
`orc` or `yrc`. The [LLVM suspension](compiler.md#backend-support) remains
in effect.

## Three reader guides

- **Model author (`import sersir`):** Start with [model defaults](start.md#model-defaults),
  [annotations](annotations.md), [layouts & variants](models.md), and
  [validation & conversions](conversions.md). Declare one grouped owner marker
  (`{.serde(...).}`, `{.serialize(...).}`, or `{.deserialize(...).}`) on your
  `object` / `ref object`, set an explicit owner privacy policy (`included`,
  `skipped`, `skipPrivate`) for private fields on exported boundaries, and mark
  structural children `flattenable` before using `flatten`.
- **Codec author (`import sersir/core`):** Follow the [codec tutorial](codecs.md).
  Write single-value `serialize` and
  `deserialize` overloads beside the nominal type, attach per-field or whole-model
  custom codecs with `with(C)` (`serialize(s, x, C)` / `deserialize(d, T, C): T`),
  use `via(W)` (`toWire(x, W): W` / `fromWire(w, T): T`) when a wire type already
  has a codec, and constrain self-describing lookahead codecs on `D: KindReader`
  (`peekKind(d): ValueKind`). Local PAIR checks validate generated schemas; manual
  `serialize`/`deserialize` overloads remain the codec author's responsibility.
- **Format author (`import sersir/protocol`).** Start with [a small reader and writer](adapters.md).
  Implement `Serializer` /
  `Deserializer` with one static `recordMode` (`NamedLayout` + `NamedField`, or
  `PositionalLayout` + `PositionalField`), optional `nextMatchedField` via
  `sersir/keys.matchKey`, optional `KindReader.peekKind`, and `{.framedPresence.}`
  only when `readPresence` always consumes wire bytes. Never rely on private
  generator internals or slot indices. Verify against [sersir/conformance](conformance.md).

## Choose a boundary

| Client | Import | Contract |
|---|---|---|
| Application model | `sersir` | [Registration](start.md#model-defaults), [annotations](annotations.md), [layouts](models.md) and [conversions](conversions.md) |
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
5. Check [annotation binding](annotations.md#hooks-and-explicit-codecs): keep `defaultValue` to
   bare default, literals, named constants, or simple enum members; use
   `defaultWith(initial[int])` for zero-argument factories.
6. Check `SersirProtocolVersion == 4` and run the [adapter suite](conformance.md).
   Keep wire fixtures for signedness, optional values and native bytes.

### Migrating to Sersir 1.0

Sersir 1.0 unifies automatic model derivation on a single grouped owner marker
on the type declaration and removes pre-1.0 competing mechanisms:

| Pre-1.0 API | Sersir 1.0 replacement |
|---|---|
| `deriveSerde(Model)` / `deriveSerde(A, B)` / `deriveSerialize` / `deriveDeserialize` | Put `{.serde(...).}`, `{.serialize(...).}`, or `{.deserialize(...).}` directly on the declaring type |
| `{.serdeOptions(...).}` + `derive*`, `configured` | Group all options inside the single owner marker; for external types use `with(C)`, a nominal wrapper (`via(W)`), or manual overloads |
| `serializeWith`, `deserializeWith`, `deserWith` | Use `with(C)` (`serialize(s, x, C)` / `deserialize(d, T, C): T`), requiring only active directions |
| `fromWire`, `tryFrom`, `into`, `tryInto` pragmas | Use `via(W)` with `toWire(x, W): W` / `fromWire(w, T): T`; effects follow signatures |
| Complex `defaultValue: expr` | Keep `defaultValue` to bare default, literals, named constants, or simple enum members; use `defaultWith(make)` for zero-argument factories |
| `aliases(...)` replacing `renameAll` style | `aliases(...)` is additive exact input spellings alongside the canonical name (`renamed` > `renameAll` > field name); list legacy spellings explicitly |
| Bare `Opt[T]` accepting missing keys | Bare `Opt[T]` requires the key (`null`/`nil` reads `none`); use `omitNone` (named formats) or explicit `defaultValue`/`defaultWith` to omit/restore absence |
| Directional skips/names/predicates inside `{.serde.}` | Split into directional `{.serialize.}` / `{.deserialize.}` models, or use symmetric `skipped`, `omitNone`, canonical names and `aliases` |
| Implicit export of private fields / implicit `flatten` | Declare explicit owner privacy (`included`, `skipped`, `skipPrivate`) and explicit owner `flattenable` on flattened child records / untagged native sums |
| `onUnknownKeys(report(model, key))` | Use `onUnknownKeys(report(key: string))` (called once per unknown key before skipping) |
| `nil` `ref object` | Wrap nullable references in `Opt[T]`; bare `nil` `ref object` fails with `invalidValue` |
| Protocol 3 `FieldKey`, `nextKnownField`/`nextPlannedField`, bool mode | Protocol 4 (`SersirProtocolVersion = 4`), `NamedLayout`/`PositionalLayout`, single optional `nextMatchedField` |
| MessagePack `peekKind(d): MsgKind` | Exact adapter probe renamed to `peekMsgKind(d): MsgKind`; protocol `KindReader` uses `peekKind(d: var MsgReader): ValueKind` |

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
Dagon indexes dependencies too. Generator helpers on the `sersir/plugin/markers`
page are internal even when visible in the index.
[Document borrowing](ownership.md#borrow-a-document) remains experimental
on this compiler. Use owned data across asynchronous boundaries. A scoped
callback must consume its slice before returning.

## Wire and data versioning

Protocol 4 versions the **source contract** between Sersir and format adapters;
it is never written on the wire and does not version application data.
Application schemas evolve independently:

- Test changes to field names, defaults, layouts and conversions against
  independent wire fixtures (not only round-trips).
- Named readers accept legacy spellings with additive `aliases` and can evolve
  optional fields with `omitNone` or explicit defaults.
- Positional records (such as Sersir Postcard) carry no field names on the wire:
  changing field order, width or types can silently reinterpret bytes. Version
  persistent positional schemas explicitly outside the payload. Sersir Postcard
  has its own dialect and requires matching peers.

## Release verification

Run `tools/ci.sh test`, `tools/ci.sh docs`, `tools/ci.sh integration`,
`tools/ci.sh candidate`, and `tools/ci.sh pnak` on the exact candidate SHAs
before tagging. Check [tpublic](../tests/tpublic.nim), [tcontract](../tests/tcontract.nim),
[tprotocol4](../tests/tprotocol4.nim), and the [three-format tests](../tests/integration/positional/reading.nim).
Review [compiler exceptions](compiler.md) before changing the Nimony pin.

Keep the tested commits reachable when merging coordinated changes. A squash
or rebase can leave both the CI checkouts and Pnak installs pointing at
unreachable commits. If the revisions change, repeat the two pinning steps.

1. Freeze the core commit. In each adapter update both the `requires` line
   in its `.nimble` file and the core `ref` in `.github/workflows/ci.yml`.
2. Commit only the three adapter `ref` updates in the core workflow. This
   last commit keeps the core used by consumers identical to the one tested.

Run the following from the core with the three adjacent checkouts clean.
Use the adapter commits from [the integration job](../.github/workflows/ci.yml),
even after merging. The job checks pins and Pnak on manual dispatch and
when a PR tip or a push to `main` updates the adapter refs. For a merge
commit the candidate tool also checks the release branch's parent to find
the pinned core. Every integration job exercises the candidate self-tests.

```bash
repos=(. ../sersir_json ../sersir_msgpack ../sersir_postcard)
manifest=$(mktemp)
tools/ci.sh candidate record "$manifest" "${repos[@]}"
tools/ci.sh candidate check "$manifest" "${repos[@]}" --check-manifests --check-core-ci
tools/ci.sh pnak "${repos[@]}"
```

Repeat integration on the final SHAs. Publish the compatible revisions
together and include the [changelog](../CHANGELOG.md) in the release notes.
