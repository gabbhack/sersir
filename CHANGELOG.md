# 0.2 (unreleased)

- **Migration:** `deriveSerde` and `deriveDeserialize` now skip unknown keys
  like `{.serde.}`. To keep strict decoding, add `{.denyUnknownFields.}` to
  the explicitly registered type, or use `{.serde(denyUnknownFields).}`.
  Group multiple options in `serdeOptions(...)` or `serde(...)`. Choose either
  strictness or `onUnknownKeys`, not both.
- Register each direction once. An alias refers to the same model. Keep
  explicit registrations in a single module. A value and its `ref` can
  have separate registrations.
- Export hooks used across modules from the model module. A type-only import
  suffices, including nested models. Quoted and plain names follow the
  same rule. See [annotations](docs/annotations.md#hooks).
- A known field and its aliases share one duplicate check, including fields
  excluded from reading. The error path uses the repeated spelling.
- Generated helpers, slots and marker predicates are not public API. Use
  `sersir` for models, `sersir/protocol` for adapters, `sersir/conformance`
  for tests. Field errors include model context at specialization.
- Protocol 1, format encodings and ownership contracts are unchanged. Borrowed
  reads remain experimental.
