{.feature: "staticContracts".}
## Use these pragmas through `import sersir`. Type options go inside one
## marker on Nimony 0.6.5. Field pragmas can be combined independently.
##
## Named readers skip unknown keys by default. Fields are required unless
## optional, excluded or defaulted. Repeating a known key, even via an alias
## or on a skipped field, fails with `duplicateField` at the second spelling.
## Positional formats require the exact active width. Conditional omission,
## one-way skips and untagged inference require named fields.
##
## Define hooks, predicates and factories beside the model and export them
## for use across modules. Hooks read or write one value, never a key,
## separator or complete message. Use `var` for the adapter and propagate
## `SerdeFailure` to preserve nested error paths.

# Also imported by the plugin to bind its own symbols. Do not instantiate
# the marker concepts in this module.
template serde*(options: varargs[typed]) {.pragma.}
  ## Generate readers and writers for an object or non-nil ref object.
  ## For native sums, named adapters use a single constructor key by default.
  ## Use `serde(tag("type"))` for an internal tag or add `content("data")`
  ## for an adjacent payload. Both require the tag first. Positional adapters
  ## use the zero-based constructor index and reject named-only layouts.

template serialize*() {.pragma.}
  ## Generate only the writer for this model.

template deserialize*() {.pragma.}
  ## Generate only the reader for this model.

# Type options for explicit registration. Use one grouped pragma when a type
# needs several options: Nimony 0.6.5 drops subsequent custom type pragmas.
template serdeOptions*(options: varargs[typed]) {.pragma.}
  ## Group type options without registering a codec.
  ## Use with `deriveSerde`, `deriveSerialize` or `deriveDeserialize` after the
  ## declaration.

template transparent*() {.pragma.}
  ## Forward the only participating field without a wrapper.
  ## Exactly one field must participate per direction. There is no record or
  ## extra path segment. Defaults for excluded inputs run only after the
  ## selected value is read.

template renameAll*(style: typed) {.pragma.}
  ## Set the default style of field and constructor names in both directions.
  ## Styles: `CamelCase`, `PascalCase`, `SnakeCase`, `UpperSnakeCase`,
  ## `KebabCase`, `CobolCase`, `TrainCase`, `PathCase` and `PlainCase`.

template skipPrivate*() {.pragma.}
  ## Exclude unexported fields from both directions. By default they participate.

template skipPrivateSerializing*() {.pragma.}
  ## Omit unexported fields on write only. They are still read.

template skipPrivateDeserializing*() {.pragma.}
  ## Ignore unexported fields on read only. They are still written.

template denyUnknownFields*() {.pragma.}
  ## Reject unexpected keys with `unknownField`.
  ## Explicitly skipped fields are known. Do not combine with `onUnknownKeys`.

template onUnknownKeys*(hook: typed) {.pragma.}
  ## Call `hook(modelName, key)` before skipping each unknown value.
  ## The model name is static, the key is a string. Return to skip or call
  ## `reject` to fail. Skipping requires adapter support for `skipValue`.

# Field and model operations.
template validate*(hook: typed) {.pragma.}
  ## Call `hook(value)` after reading or before writing.
  ## Call `reject` to report a failed check. Readers check the selected fields
  ## (including defaults) before the model. Writers check the model before
  ## emitted fields.

template fromWire*(wire, hook: typed) {.pragma.}
  ## Read a `wire` value and convert it with non-raising `hook(value)`.
  ## Missing fields use model-typed defaults without conversion. Keep
  ## conversions acyclic.

template tryFrom*(wire, hook: typed) {.pragma.}
  ## Like `fromWire`, but the conversion can raise `SerdeFailure`.

template into*(hook: typed) {.pragma.}
  ## Write the result of non-raising `hook(value)` instead of the model or field.
  ## Do not combine with another write codec for the same value.

template tryInto*(hook: typed) {.pragma.}
  ## Like `into`, but the projection can raise `SerdeFailure`.

# Field annotations. defaultValue and untagged also apply to types.
template flatten*() {.pragma.}
  ## Insert a `flattenable` value record's fields into the parent in declaration
  ## order. No wrapper key or path segment is added. Only the parent handles
  ## unknown keys. Do not combine with other annotations on this field.

template flattenable*() {.pragma.}
  ## Opt a value record into structural export via `flatten`.
  ## Only the declaring owner can grant `flattenable`. Exported leaves keep
  ## their owner's naming, privacy, defaults, hooks and field validators;
  ## unknown-key policies, whole conversions and model validators are excluded.

template renamed*(name: typed) {.pragma.}
  ## Override both wire names with a string literal or naming style.

template renameSerialize*(name: typed) {.pragma.}
  ## Override only the emitted name.
  ## Make sure a reader also accepts it if the same model must read its own
  ## output.

template renameDeserialize*(name: typed) {.pragma.}
  ## Override only the accepted canonical name.

template aliases*(names: varargs[typed]) {.pragma.}
  ## Add exact accepted input spellings alongside the canonical name.
  ## Does not replace `renameAll` or implicitly add the original field name.
  ## Can be combined with `renamed` or `renameDeserialize`.

template defaultValue*(value: varargs[typed]) {.pragma.}
  ## Supply a default for a missing or excluded field.
  ## A bare annotation uses `system.default(T)`. With one argument, accepts a
  ## literal, a named constant, or a simple enum member of a compatible type.
  ## For computed values or factory calls, extract a zero-argument function and
  ## use `defaultWith(make)`. Field defaults override model defaults and never
  ## replace an explicit null or malformed value.

template defaultWith*(factory: typed) {.pragma.}
  ## Supply a missing or excluded field value by calling `factory()` once on restore.
  ## Accepts a named zero-argument factory, optionally module-qualified and/or
  ## specialized (for example `defaultWith(make)` or `defaultWith(m.make[T])`).
  ## Mutually exclusive with `defaultValue`.

template omitNone*() {.pragma.}
  ## Omit an outer `none` value on named writes and restore outer `none` when
  ## the key is missing on named reads. Applies only to normal `Opt[T]` fields.
  ## Not supported on positional layouts or combined with defaults/skips.

template skipped*() {.pragma.}
  ## Never emit or load this field. Use its default on read.
  ## Symmetric exclusion removes the slot from a positional record too.

template included*() {.pragma.}
  ## Explicitly include an unexported field in the schema on a public boundary.
  ## Applies only to private fields and cannot be combined with skip annotations.

template skipSerializing*() {.pragma.}
  ## Never emit this field. Read it normally.

template skipDeserializing*() {.pragma.}
  ## Ignore the incoming value and use the field default. Still emit it.

template skipSerializeIf*(predicate: typed) {.pragma.}
  ## Omit a named field when `predicate(value)` is true.
  ## Evaluated once per active field. Provide a read default when omission
  ## should be accepted.

template serializeWith*(writer: typed) {.pragma.}
  ## Call `writer(value, adapter)` to write one field value.

template deserializeWith*(reader: typed) {.pragma.}
  ## Call `reader(adapter)`; pass an explicit specialization if needed.
  ## An explicit specialization receives no additional type arguments.

template deserWith*(codec: typed) {.pragma.}
  ## Use one codec for both directions.
  ## Select `serialize(codec, value, adapter)` and `deserialize(codec, adapter)`
  ## in the model module. Export both operations and the codec type for use
  ## across modules. Do not combine with directional hooks.

template untagged*() {.pragma.}
  ## Infer a branch from disjoint keys instead of writing a tag.
  ## Use on a native sum type or an explicit boolean or ordinal enum
  ## discriminator. One empty branch may be the fallback. Conflicting evidence
  ## fails.

# A compiler-owned module witness for both derivation paths. Specialize
# once per model, not once per backend, direction or adapter. No value
# of this type is constructed.
type CodecSite*[T] = object

template ssWriteBody*[T, A](model: typedesc[(T, )]; site: static[string]; context: typedesc[CodecSite[T]];
    operands: (A, T); adapterType: typedesc[(A, )])
    {.plugin: "derivecodec".}
template ssReadBody*[T, A](model: typedesc[(T, )]; site: static[string]; context: typedesc[CodecSite[T]];
    operands: (A, T); adapterType: typedesc[(A, )])
    {.plugin: "derivecodec".}
template ssReadBodyWith*[T, A](model: typedesc[(T, )]; site: static[string]; hints: static[string];
    context: typedesc[CodecSite[T]]; operands: (A, T); adapterType: typedesc[(A, )])
    {.plugin: "derivecodec".}
template ssPlanDump*[T](model: typedesc[(T, )]; hints: static[string] = ""): string {.plugin: "derivecodec".}
template ssHasMarker*(candidate: typed; marker: untyped): bool {.plugin: "derivecodec".}
template ssCheckBinding*(owner, label: static[string]; candidate: typed; head: varargs[typed])
    {.plugin: "derivecodec".}
template ssCheckConst*[T](value: static[T]) = discard
template ssBindExpr*(client: static[string]; body: untyped; names: typed; receivers: varargs[typed])
    {.plugin: "derivecodec".}
template ssRegister*(op: static[string]; models: varargs[typed]) {.plugin: "derivecodec".}
