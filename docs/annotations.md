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
second custom type pragma. Field pragmas remain independent, including
those in the selected `when`, `elif` or `else` arm of a generic object.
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

## Transparent wrappers and flat records

```nim
import sersir, std/assertions
from packed import reader, PackedWriter

type
  Id[T] {.serde(transparent).} = object
    value: T
    cache {.skipped, defaultValue: 9.}: int
  Header = object
    id: Id[int]
  Row = object
    header {.flatten.}: Header
    count: int

deriveSerde(Row)
var input = reader([7'u8, 3])
var output: PackedWriter
try:
  let row = decode(input, Row)
  assert row.header.id.value == 7 and row.header.id.cache == 9
  assert encode(output, row) == @[7'u8, 3]
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

A named format sees `id` and `count`, in that order. There is no `header`
key, `value` key, extra positional element or extra diagnostic path segment.
An error in the ID is at `/id`, or at the root for a top-level `Id[int]`.

**`transparent`** is a type option. Use `serde(transparent)`,
`serialize(transparent)` or `deserialize(transparent)`. For explicit
registration put `transparent` (or `serdeOptions(transparent)`) on the
object or `ref object` and call the usual `derive*` routine. Use one custom
type pragma. For `Alias = Payload` or `Link = ref Payload`, annotate
`Payload`, not the alias. Only the reference needs a
[separate registration](models.md#registration-and-visibility).

```nim
import sersir

type
  Payload[T] {.transparent.} = object
    value: T
  Alias[T] = Payload[T]
  Link[T] = ref Payload[T]

deriveSerde(Alias[int], Link[int]) # Also registers Payload[int].
```

- Exactly one field must participate **per generated direction**, including
  fields from `object` and `ref object` bases. `skipped`, `skipSerializing`
  and `skipDeserializing` select fields; input and output can use different
  ones. A read constructs the wrapper once. Excluded fields still get their
  normal defaults.
- The selected field uses its usual codec or hook, even for an optional,
  sequence, record, variant or another wrapper. No record or key operations
  are required. The value is never absent: `Id[Opt[int]]` accepts a null,
  but an enclosing `id: Id[Opt[int]]` is still required. Use `Opt[Id[int]]`
  or a default on `id` for a missing key. Invalid input never selects a default.
- No renames, aliases, conditional omission, flattening, unknown-key policy
  or record naming on the wrapper. Field defaults require an excluded input;
  type defaults supply excluded fields only. Use a non-variant object or
  non-nil ref object.
- A cycle of transparent calls (such as `A → Box[A] → A`) is a compile-time
  error in that direction. `Box[Box[int]]` is finite. Records and sequences
  can consume framing before recurring. A hook or custom codec is responsible
  for making progress itself.
- For a cycle through `Opt`, such as `Chain → Opt[Chain] → Chain`, JSON and
  MessagePack accept null but reject a non-null input with `unsupportedValue`:
  checking presence would leave the same token unread. Readers that consume
  a flag can mark `readPresence` with [`{.framedPresence.}`](../DESIGN.md#structural-annotations)
  to read finite chains. Ordinary options and finite writes are unchanged.

**`flatten`** is the only Sersir annotation allowed on the container field.
It inserts a concrete value object's fields at that position, base first,
recursing through further `flatten` fields. A value object can inherit from
a `ref object`; the field itself cannot be a ref. The child needs no registration.
This explicitly selects its **structure**, not a whole-child codec. Ordinary
leaves, including transparent ones, still use open codecs and adapters.

- Every leaf retains its declaring type's names, aliases, defaults, skips,
  predicates and hooks. Only the enclosing record handles unknown keys;
  nested strictness and handlers apply when reading that child separately.
  A container is always constructed, even if empty. Missing leaves follow
  their own rules, not a parent default. Missing required leaves are errors.
- All exposed keys share one dispatch table and duplicate check. Static
  conflicts in either namespace fail at codec instantiation, even across
  inherited fields, mutually exclusive case arms and recursive flattening.
  Read names include aliases and reserved skipped keys. Write names include
  conditional fields, but not fields always omitted on write. An alias and
  the canonical name in one message are duplicates, not two assignments.
- Positional formats concatenate the leaves. Existing named-only rules still
  apply to the whole result, including one-way skips and `skipSerializeIf`.
  A variant can contain a flattened field. Only the active branch constructs
  it; existing selector and untagged rules apply to the exposed leaves.
- Do not flatten `Opt`, refs, pointers, variant or transparent records,
  scalars, collections, opaque storage or unions. There is no container key
  to distinguish absence, null, identity or a branch. Use an ordinary field
  instead. Private access follows the existing registration rules.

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
Every accepted spelling shares one presence flag. Matching is exact and
case-sensitive. The compiler checks duplicate inputs and duplicate outputs
separately. A one-way rename can write a key that the reader ignores or
assigns to another field. For example, writing a defaulted `count` as `n`
without accepting `n` can silently restore the default on the next read.
Include `aliases("n")` if both versions must round-trip.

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

## Validation and conversions

Use [validate, fromWire, tryFrom, into and tryInto](conversions.md) to check
values or map them to a wire type without touching an adapter.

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

For a [native sum](models.md#choose-a-named-sum-layout), put `untagged`
on the type, e.g. `serde(untagged)`. Use `tag("type")` for an internal tag
or `tag("type"), content("data")` for an adjacent one. The same options
work inside `serdeOptions` with explicit registration.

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
- Discarding a value requires `skipValue(var reader)`. See the [shared decode limits](limits.md). Adapters set their
  own depth limits and must reject malformed skipped values.
