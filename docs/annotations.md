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

A bare factory name requests `factory[T]()`; a bare constant supplies its
value. Only a missing or excluded field evaluates its default.

`defaultValue` accepts literals, names, parentheses, calls (including named
arguments), prefix and infix operators, constructors, tuples, array literals
and selectors such as `settings.n`, `Mode.hard` and `State.Start(n: 4)`.
An enum or sum type alias can select a member of its underlying type.
A selector cannot stand for a call to a client function.

Names resolve in the declaring module, then `system`, then `std/opt`.
Grouping a callee does not change lookup. A value named after the file
cannot supply an extra argument. `Point()`, `Key(7)` and `Id[int](12)`
construct or convert; `pick[int](12)` calls a specialized routine. A
proc-valued `let` or `var` in the model shadows imported routines. This
also applies to prefix and infix operators. Normal synchronization rules
for globals still apply. See [lookup tests](../tests/tlookup.nim).

A model overload wins a tie; an exact library match beats a model
conversion. When both groups match, Sersir can compare up to three
arguments and common library labels. If it reports `unsupported mixed
overload` or `competing conversions`, move the call into a model-local
function. A sole match needs no such comparison. See [call tests](../tests/tcallscope.nim).

The same lookup applies to implicit `default(T)` for `defaultValue`,
`skipped` and `skipDeserializing`. Export custom overloads, including
templates, for cross-module use. `system.default(bool)` always requests
the built-in `false`.

**Nested defaults:** Nimony fills omitted object fields at the construction
site. Even `system.default(Inner)` and `Inner()` can pick a client's
`default(bool)` for `Inner.flag`. This also affects bare `defaultValue`
on an `Inner` field. To fix construction in the model module, define
`func makeInner*(): Inner = default(Inner)` there and use
`defaultValue: makeInner()`. Use a non-generic function, not a template.
See the [model factory](../tests/callowner.nim) and [client test](../tests/tcallscope.nim).

An inherited field keeps its declaring module. A parameter in `f(N = N)`
replaces the value, not the label. See [local](../tests/tdefaultlocal.nim)
and [type-only](../tests/tdefaultscope.nim) calls.

For indexing, control flow, method syntax or other imports, put the expression
in a function beside the model and use `defaultValue: makeDefault()`.
See [default tests](../tests/tdefaults.nim).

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

Declare hooks and predicates beside the model. Functions, procedures and
templates can serve as hooks. Use a plain or backtick-quoted
name, optionally qualified by the declaring module. Explicit specializations
such as `skipSerializeIf(omit[int])` and `deserWith(Offset[Tag])` bind both
the head and its arguments. `deserializeWith(read[int])` calls `read[int](reader)`
without adding more type arguments. Record and field options use the same
[concrete type and static arguments](../tests/tspecialize.nim).

For `deserWith`, declare `Codec` and the selected `serialize` / `deserialize`
overloads in the model module. Export them for cross-module use. With
[`deserWith(C)`](../tests/tcodecparam.nim), the codec type must belong to
the module declaring the field. For `C = Shift[int]`, the declaration of
`Shift` determines ownership, not the instantiation site. Client overloads
cannot replace or supply a missing operation. Ordinary field codecs and
adapter operations still use open overload resolution. See
[specialized hooks](../tests/thookscope.nim).

Export hooks, default providers and referenced types for cross-module use.
Importing the outer type is enough; nested models and inherited fields keep
their own bindings, even when two modules have the same filename. A client
symbol cannot stand in for a private hook. Private hooks work within the
model module. See the [binding](../tests/tbinding.nim),
[type-only import](../tests/thandlers.nim) and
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
