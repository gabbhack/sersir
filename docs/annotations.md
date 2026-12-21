# `serde:` annotations

Import `sersir/derive`. Put **type declarations only** in the module-level
`serde:` block. The NIF plugin consumes these annotations before type checking.
They are not global pragmas. Use `name(arg)` or `name: arg` for one argument.
See [running examples](../tests/tderive.nim) and the
[original deser reference](https://gabbhack.github.io/deser/deser/pragmas.html).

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
the key is a runtime string. Unknown keys are skipped by default, unlike
`deriveSerde`. A callback may `reject(unknownField, message)` before the skip.
Explicitly ignored fields do not trigger this callback.

```nim
import sersir/derive

proc strict(model: static[string]; key: string) {.raises: SerdeFailure.} =
  reject(unknownField, model & ": unknown key " & key)

serde:
  type Answer {.onUnknownKeys(strict).} = object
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
  no longer needs `default(T)`. A skipped input or bare `defaultValue` does.
- `skipSerializeIf`, directional exclusion and `untagged` require the optional
  `namedFields(adapter)` capability. Packed returns `unsupportedValue` for
  those layouts. Symmetric exclusion removes a slot in both directions.
- Discarding a value requires `skipValue(var reader)`. Adapters set their
  own depth limits and must reject malformed skipped values.
