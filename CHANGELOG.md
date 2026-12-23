# Changelog

## 1.0 release candidate

- Define [source, protocol and wire compatibility](docs/release.md).
  The public source contract targets Nimony `e5cbbd77` and Protocol 2.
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
- Upgrade both adapters together. No wire, codec or ownership changes.
  Adapters check the protocol on import and bind complete-message helpers
  before passing model or state arguments. Custom codecs stay open.
  See [migration](docs/migration.md) and [measurements](bench/compile/propagation.md).

### Earlier changes

- Isolate generated field dispatch, storage, counters, bounds and variant
  checks from client overloads. A client routine named `system` no longer
  breaks registration. Ordinary codecs and adapter operations remain open.
- Bind annotation expressions in the model module, not at the decode site.
  For omitted fields of nested objects, use a [model-local factory](docs/annotations.md#presence-and-visibility).
- Reduce generated reader work for [wide records and independent cases](DESIGN.md#generated-readers).

## 0.2 migration

- `deriveSerde` and `deriveDeserialize` now skip unknown keys
  like `{.serde.}`. To keep strict decoding, add `{.denyUnknownFields.}` to
  the explicitly registered type, or use `{.serde(denyUnknownFields).}`.
  Group multiple options in `serdeOptions(...)` or `serde(...)`. Choose either
  strictness or `onUnknownKeys`, not both.
- Register each direction once. An alias refers to the same model. Keep
  explicit registrations in a single module. A value and its `ref` can
  have separate registrations.
- Export hooks used across modules from the model module. A type-only import
  suffices, including nested models. Quoted and plain names follow the
  same rule. Explicit generic hooks, default operators and field selections
  bind at the model. Move expressions outside the supported
  [annotation syntax](docs/annotations.md#presence-and-visibility) into a
  model-local function rather than relying on client imports.
- `deserWith` binds its operations as well as the codec type. Move overloads
  previously supplied by the client into the model module. Implicit and
  explicit `default(T)` use the same overloads; export model-specific defaults.
- A known field and its aliases share one duplicate check, including fields
  excluded from reading. The error path uses the repeated spelling.
- Generated helpers, slots and marker predicates are not public API. Use
  `sersir` for models, `sersir/protocol` for adapters, `sersir/conformance`
  for tests. Field errors include model context at specialization.
- Protocol 1, format encodings and ownership contracts are unchanged. Borrowed
  reads remain experimental.
