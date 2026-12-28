# Changelog

## 1.0.0-rc.1 · Protocol 4

- Add [a first model](docs/start.md), [a codec tutorial](docs/codecs.md),
  [runnable examples](examples/README.md) and [llms.txt](llms.txt).
  Build [one handbook and API reference](site/README.md) for all four packages.
- Fix writing exported fields inside flattened variant payloads. Reject a
  supplied `untagged` discriminator and validate staged fields before construction.
- Resolve qualified `with` and `via` types across modules. Check conversion
  cycles in the selected direction and respect inherited codec policies.
- Expand enum and boolean case ranges when counting constructors. Diagnose
  non-defaultable reference slots and reject nil results from custom hooks
  for required references. Apply the record mode check to `decodeBorrowed`.
- Check expected diagnostics and coordinated dependency pins in CI.

- **Protocol 4 (`SersirProtocolVersion = 4`):** Static `NamedLayout` /
  `PositionalLayout` record modes, non-parametric base `Deserializer`,
  `NamedDeserializer` (`NamedField`) / `PositionalDeserializer` (`PositionalField`),
  single optional `nextMatchedField` accelerator, optional `KindReader` (`peekKind`
  returning `ValueKind`), and compile-time rejection of named-only layouts on
  positional adapters. See [migration guide](docs/release.md#moving-from-protocol-3-to-4).
- **Unified owner-marker API:** Single grouped `{.serde(...).}`, `{.serialize(...).}`,
  or `{.deserialize(...).}` on declaring `object` / `ref object` types; removed
  competing `deriveSerde`/`deriveSerialize`/`deriveDeserialize`/`serdeOptions`/`configured`.
  Explicit owner privacy (`included`, `skipped`, `skipPrivate`) with D2/D2+ checks
  and controlled `invalidValue` rejection of bare `nil` `ref object`.
- **Validated schema plan & local PAIR:** Compile-time `SchemaPlan` / `LayoutPlan`
  validating paired `{.serde.}` consistency on declarations without instantiating
  unused directional bodies; unambiguous default enum string mapping; additive
  `aliases`, D1 `Opt[T]` (`omitNone` for named absence), and RFC 6901 error paths
  from actual received spellings.
- **Extensions & composition:** Replaced legacy hook pragmas with `with(C)`,
  `via(W)` (`toWire`/`fromWire` with sink/effect checks and static multi-hop cycle
  guards), `onUnknownKeys(report(key))`, `validate(check)` ordering, `{.framedPresence.}`
  cycle guards, `flattenable` structural export, non-Cartesian constructor graph for
  independent `case` children, and direct `flatten` of `flattenable, untagged` native sums.
- **Verification & tooling:** Shared `sersir/binary.takeBytes`, pure Nimony
  file-based `tests/reject/runner.nim` (`tests/reject/{schema,nimony}/`) with A40
  meta-checks, `.s.nif` constructor-parity checker `tests/check_ctors.nim`,
  coordinated 4-SHA `tools/candidate.nim` (`tools/ci.sh candidate`), and 4-consumer
  Pnak install matrix `tests/pnak_matrix.nim` (`tools/ci.sh pnak`).

## Historical pre-1.0 · Protocol 3 (breaking, superseded by Protocol 4)

- Pre-1.0 Protocol 2 → 3 adapter break (superseded in 1.0 by
  [Moving from Protocol 3 to 4](docs/release.md#moving-from-protocol-3-to-4)):
  introduced typed event positions, container sizes and separate known/planned
  key results. No protocol marker is written to messages.
- Use checked generics, explicit annotation expressions and model-first name
  resolution. Remove speculative overload probes and the dispatch module.
- Check bounds and effects, make live owners non-copyable, move decoded
  sequence elements and field slots, and guard ownership in integration CI.

## Historical 1.0.0-rc · Protocol 2 (superseded)

- Add optional [schema plans](docs/design.md#generated-key-dispatch-and-optional-accelerator) for
  static field writers and fast named readers. Existing Protocol 2 adapters
  kept their operations in this candidate.

- Define [source, protocol and wire compatibility](docs/release.md).
  This candidate targeted Nimony `e5cbbd77` and Protocol 2.
- Preserve the supplied alias for an inactive field in a variant.
  Accept distinct wire subtypes and reject recursive conversions through
  optional wrappers. Custom conversion chains must remain acyclic.

## Changes since the initial API

### 0.7 · Positional messages

- Add [Sersir Postcard](https://github.com/gabbhack/sersir_postcard) as an
  independent adapter. Test one model against three independent wire vectors.
  No new protocol operation or format dependency in the core.

### 0.6 · Runtime

- [Reuse output buffers](docs/ownership.md#reuse-a-writer-buffer) in JSON and MessagePack.
  Verify conversion errors and empty destinations across both writers.
- Reuse JSON stream tokens for scoped text reads. Initialize MessagePack
  cursors through an output parameter.

### 0.5 · Decode limits

- Share [decode limits](docs/limits.md) across adapters. The default container
  depth is 128. Set finite byte and item limits at untrusted boundaries.
- Share byte-backed text views through `sersir/binary`. The required
  Protocol 2 operations stay unchanged.

### 0.4e · Validation and conversions

- Check fields and complete models on input and output. Convert between model
  and wire types with [model-bound callbacks](docs/conversions.md).
  Keep error paths, including aliases, and propagate native `SerdeFailure`.

### 0.4d · Native sum layouts

- Keep external tags by default. Choose [internal, adjacent or untagged](docs/models.md#choose-a-named-sum-layout)
  for named formats. The reader needs the tag first or disjoint field names.
- Check tag collisions, duplicate fields and ambiguous evidence. Positional
  adapters keep ordinal tags and reject named-only layouts.

### 0.4c · Record layouts

- Add [transparent wrappers and flattened value records](docs/annotations.md#transparent-wrappers-and-flat-records)
  to both registration styles. Check exposed names and aliases at compile
  time. No protocol change; unannotated records keep their wire layouts.
- Keep `ref object` bases out of a wrapper's reference depth. Check inherited
  cycles and allow `flatten` on value objects with reference bases.
- Reject `transparent` on explicitly registered value and ref aliases,
  including generic specializations. Annotate the target object instead.
- Preserve all field annotations in active generic `when` arms, including
  inherited fields and ordinary records.
- Reject non-progressing transparent cycles per specialization and direction.
  Recursive options still accept null. To read finite chains, mark the
  consuming `readPresence` procedure with `{.framedPresence.}`. Unrelated
  `consumesPresence` overloads no longer bypass the check.

### 0.4b · Protocol 2 (breaking)

- `encode`, `decode` and `decodeBorrowed` return values directly and raise
  `SerdeFailure`. Conformance helpers expect the same boundary. `diagnostic`
  still returns an owned `SerdeError`. No `Result`, `Ok` or `Err` exports.
- The wire formats, codecs and ownership rules are unchanged.
  Adapters check the protocol on import and bind complete-message helpers
  before passing model or state arguments. Custom codecs stay open.
  See [measurements](bench/compile/propagation.md).

### Earlier changes

- Isolate generated field dispatch, storage, counters, bounds and variant
  checks from client overloads. A client routine named `system` no longer
  breaks registration. Ordinary codecs and adapter operations remain open.
- Bind annotation expressions in the model module, not at the decode site.
  For omitted fields of nested objects, use a [model-local factory](docs/annotations.md#presence-and-visibility).
- Reduce generated reader work for [wide records and independent cases](docs/design.md#generated-readers).

## 0.2

- Unify unknown-key handling across marked and explicitly registered models.
- Check duplicate registrations and duplicate fields, including aliases.
- Bind hooks, codecs and default expressions in the declaring module.
