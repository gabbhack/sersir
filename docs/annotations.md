# Model annotations

`import sersir` in the model and in code that uses it. Pick **one** row per
direction. All forms use the same typed NIF generator. An unmarked object
without registration has no automatic codec.

| Generate | On the type | After the declaration |
|---|---|---|
| Both | `{.serde.}` | `deriveSerde(User)` |
| Write | `{.serialize.}` | `deriveSerialize(User)` |
| Read | `{.deserialize.}` | `deriveDeserialize(User)` |

Put record options inside the marker. With explicit registration use a
single type option directly, or group several in `serdeOptions`. The latter
sets policy only; it does not register a model. Nimony 0.6.5 can drop the
second custom type pragma. Field pragmas remain independent.
Use `name(arg)` or `name: arg` for one field argument.

```nim
import sersir

type
  User {.serde(renameAll(SnakeCase), denyUnknownFields, skipPrivate).} = object
    firstName* {.aliases("name", SnakeCase).}: string
    token: string
  Entry {.serdeOptions(renameAll(SnakeCase), denyUnknownFields, skipPrivate).} = object
    itemId*: int
    cache: string

deriveSerde(Entry)
```

Validation runs when a codec is instantiated. Test both directions for each
adapter you ship. See [field tests](../tests/tderive.nim) and
[registration tests](../tests/tregistration.nim).

## Names

| Annotation | Scope | Effect |
|---|---|---|
| `renameAll(SnakeCase)` | Record | Set the default style in both directions. |
| `renamed("id")` | Field | Set both wire names. |
| `renameSerialize("new")` | Field | Change only the emitted key. |
| `renameDeserialize("old")` | Field | Change only the accepted key. |
| `aliases("login", SnakeCase)` | Field | Accept the declared name and listed alternatives. |

Field settings override record settings. `aliases` replaces the read side of
`renameAll`, **not** the write side. Include the output style as an alias when
round-tripping. `aliases` conflicts with `renamed` and `renameDeserialize`.
Every accepted spelling shares one presence flag. Read and write collisions
between fields fail at compile time. Matching is exact and case-sensitive.

Use a string literal or a style for each field name. `renameAll` takes a style.
The converter splits ASCII capitals, `_` and `-`; it has no acronym dictionary.

| Style | `firstName` | Style | `firstName` |
|---|---|---|---|
| `CamelCase` | `firstName` | `PascalCase` | `FirstName` |
| `CobolCase` | `FIRST-NAME` | `TrainCase` | `First-Name` |
| `KebabCase` | `first-name` | `PathCase` | `first/name` |
| `SnakeCase` | `first_name` | `UpperSnakeCase` | `FIRST_NAME` |
| `PlainCase` | `first name` | | |

## Presence and visibility

| Annotation | Scope | Effect |
|---|---|---|
| `skipped` | Field | Neither write nor load. |
| `skipSerializing` | Field | Never write; still read. |
| `skipDeserializing` | Field | Still write; discard input for this key. |
| `skipSerializeIf(p)` | Field | Omit if `p(value)` returns true. Evaluate once per active field. |
| `skipPrivate` | Record | Exclude unexported fields in both directions. |
| `skipPrivateSerializing` | Record | Exclude unexported fields on write. |
| `skipPrivateDeserializing` | Record | Exclude unexported fields on read. |
| `defaultValue` | Either | Missing → `default(T)`. With an argument, use a value or `factory[T]()`. |

A field default overrides the record default. Without either, an absent `Opt`
is `none`, a skipped input field keeps `default(T)`, and other missing fields
fail. A default never recovers from malformed input or replaces an explicit
`null`. Pair conditional omission with a read default when needed. A private
field is not a secret unless you exclude it.

A bare factory name requests `factory[T]()`. A value expression such as
`high(int)`, `default(int)`, `newSeq[int](3)` or `some(3)` is evaluated
only when needed. Unqualified names in these expressions resolve in the
model module, then `system` and `std/opt`. Use a model-local factory for
expressions that depend on other imports.

## Unknown keys

Both registration styles skip unknown keys by default. Use `denyUnknownFields`
on an explicitly registered type or `serde(denyUnknownFields)` to reject them
with `unknownField`. Combining it with `onUnknownKeys` is an error. Explicitly
ignored keys are known and skipped even in strict mode; they never trigger a
callback. Skipping without adapter support fails with `unsupportedValue`.
A repeated known key or alias gives `duplicateField` at the second spelling,
even for an excluded field. A missing required field gives `missingField`.

## Hooks

| Annotation | Scope | Generated operation |
|---|---|---|
| `serializeWith(write)` | Field | `write(value, writer)` |
| `deserializeWith(read)` | Field | `read[FieldType, D](reader)` if available, else `read(reader)` |
| `deserWith(Codec)` | Field | `serialize(Codec, value, writer)` and `deserialize(Codec, reader)` |
| `onUnknownKeys(report)` | Record | `report(modelName, key)` before skipping an unknown value |

A field hook handles exactly one **value**, not the key, separator or entire
message. Use `var S` / `var D` and declare `{.raises: SerdeFailure.}` if needed.
`deserWith` excludes both directional hooks. The model name is a string literal;
the key is a runtime string. The callback may return to skip or call
`reject(unknownField, message)` to fail.

Declare unqualified hooks, predicates and default providers beside the model.
Export them for cross-module use. Plain and backtick-quoted names bind to
the declaring module, even through a nested model. A matching client
procedure cannot stand in for a private hook. Private hooks work within
the model module. Explicit module paths must be visible where the codec is
instantiated. See the [type-only import](../tests/thandlers.nim) and
[transitive import](../tests/ttransitive.nim) tests.

```nim
import sersir

proc strict(model: static[string]; key: string) {.raises: SerdeFailure.} =
  reject(unknownField, model & ": unknown key " & key)

type Answer {.serde(onUnknownKeys(strict)).} = object
  case success {.untagged.}: bool
  of true: value: int
  of false: error: string
```

## `untagged`

On an explicit `bool` or ordinal enum discriminator, omit the tag and infer
one branch from its keys. `{"value":5}` selects `true`; `{"error":"no"}`
selects `false`. Evidence for two branches fails. A single empty branch may
serve as the fallback; otherwise no evidence fails too.

Use one selector per branch. Each nonempty branch needs a direct, unconditional
key visible under the same name in both directions. No other annotation may
share the inferred tag. Explicit tags support grouped labels and renaming;
do not skip or conditionally omit a selector. Under `skipPrivate`, export
its field or use `untagged`. A record default does not implicitly default
its selector.

## Boundaries

- See [model layouts](models.md) for native sums, generic parameters,
  inheritance, ordinary tags, nested cases and references. A required field
  does not need `default(T)`. A skipped input or bare `defaultValue` does.
- `skipSerializeIf`, directional exclusion and `untagged` require the optional
  `namedFields(adapter)` capability. Packed returns `unsupportedValue` for
  those layouts. Symmetric exclusion removes a slot in both directions.
- Discarding a value requires `skipValue(var reader)`. Adapters set their
  own depth limits and must reject malformed skipped values.
