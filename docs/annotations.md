# Model annotations

See [registration](../src/sersir.nim) and the [annotation reference](../src/sersir/plugin/markers.nim)
for the complete API. Here are two equivalent ways to apply a naming style,
reject unknown fields and omit private ones. Choose one per direction.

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
    firstName* {.aliases("name").}: string
    token: string
  Entry {.serdeOptions(renameAll(SnakeCase), denyUnknownFields, skipPrivate).} = object
    itemId*: int
    cache: string

deriveSerde(Entry)
```

Validation runs when a codec is instantiated. Test both directions for each
adapter you ship. See [field tests](../tests/tderive.nim) and
[registration tests](../tests/tregistration.nim).

## Paired vs directional declarations (S19 contract)

See [Paired schema boundary](design.md#paired-schema-boundary-s19) for the full
normative specification and proof boundary. Under the 1.0 contract, the owner
marker selects whether a model defines one paired schema or a single direction:

| Declaration | Mode | Permitted options |
|---|---|---|
| `{.serde(...).}` | Paired (read + write) | Symmetric schema options only: canonical names, `aliases`, `skipped`, `skipPrivate`, `omitNone`, `defaultValue` / `defaultWith`, `transparent` (one shared participant), `with(C)`, `via(W)`, `validate`. |
| `{.serialize(...).}` | Write only | Write-side options, including directional `renameSerialize`, `skipSerializing`, `skipPrivateSerializing`, and `skipSerializeIf(predicate)`. No reader required. |
| `{.deserialize(...).}` | Read only | Read-side options, including directional `renameDeserialize`, `skipDeserializing`, and `skipPrivateDeserializing`, plus incomplete projections. No writer required. |

- **Forbidden in `{.serde(...).}`:** `renameSerialize`, `renameDeserialize`,
  `skipSerializing`, `skipDeserializing`, `skipPrivateSerializing`,
  `skipPrivateDeserializing`, and `skipSerializeIf`. `skipSerializeIf(pred)`
  evaluates `pred(value): bool` once on write and does not define how a missing
  field is restored on read.
- **Separate contracts:** If one business value needs two asymmetric wire
  contracts, declare separate directional types or explicit codecs instead of
  placing two markers on one type.
- **Local PAIR vs manual overloads:** Sersir checks library-described
  directions jointly on declarations (without instantiating the unused
  direction) and rejects explicitly one-way nested models (e.g., a
  `{.deserialize.}` child inside a `{.serde.}` parent or `seq[Child]`). By
  contrast, ordinary manual `serialize` / `deserialize` overloads are checked
  only for signature and effects; Sersir does not globally prove that arbitrary
  manual overloads are inverses (a mismatched manual writer/reader fails at
  runtime with e.g. `wrongType`, counterexample A52).

Allowed vs rejected patterns under the 1.0 PAIR contract:

```text
# Allowed: paired model with symmetric key, explicit default, or omitNone
type User {.serde(renameAll(SnakeCase)).} = object
  userId* {.aliases("id").}: int
  nickname* {.omitNone.}: Opt[string]

# Allowed: write-only model with conditional omission
type Outgoing {.serialize.} = object
  note* {.skipSerializeIf(isEmpty).}: string

# Rejected (S09 / A01): paired model with skipSerializeIf
type BadPair {.serde.} = object
  note* {.skipSerializeIf(isEmpty).}: string

# Rejected (S09 / A51): paired parent containing explicitly one-way child
type Child {.deserialize.} = object
  id*: int
type BadParent {.serde.} = object
  child*: Child
```

- **D1 (`Opt[T]` presence):** `Opt[T]` describes a nullable value, not an
  optional key. Under 1.0 (implemented in S20), an ordinary `age: Opt[int]`
  field requires the `"age"` key (`{}` fails with `missingField`, explicit
  `null`/`nil` decodes `none`, and encoding `none` emits `"age": null`). Use
  `omitNone` (for ordinary named `Opt` fields only) or an explicit default to
  allow an absent key.
- **Verification ownership:** S19 defines these rules; **S09** implements and
  verifies local PAIR checks (**A01–A04, A51–A53**) and **S20** implements and
  verifies `MissingPolicy` and D1 `Opt[T]` behavior (**A43–A44**).

## Transparent wrappers and flat records

```nim
import sersir, std/assertions
from packed import reader, PackedWriter

type
  Id[T] {.serde(transparent).} = object
    value: T
    cache {.skipped, defaultValue: 9.}: int
  Header {.serde(flattenable).} = object
    id: Id[int]
  Row {.serde.} = object
    header {.flatten.}: Header
    count: int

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
  Payload[T] {.serde(transparent).} = object
    value: T
  Alias[T] = Payload[T]
  Link[T] {.serde(transparent).} = ref object
    value: T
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
  with `omitNone` or an explicit default on `id` for a missing key. Invalid input never selects a default.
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
  a flag can mark `readPresence` with [`{.framedPresence.}`](design.md#structural-annotations)
  to read finite chains. Ordinary options and finite writes are unchanged.

**`flatten`** requires the child record's owner declaration to opt in explicitly
with **`flattenable`** (for example `{.serde(flattenable, renameAll(SnakeCase)).}`),
and excludes other field annotations except `included` on a private field.
It inserts a concrete value object's fields at that position, base first,
recursing through further `flatten` fields. A value object can inherit from
a `ref object`; the field itself cannot be a ref.
This explicitly selects the child's **structure**, not a whole-child codec:
importing a custom whole-child writer does not intercept `flatten`, while an
ordinary nested field remains open to whole-value codecs. Ordinary leaves,
including transparent ones, still use open codecs and adapters.

- Every leaf retains its declaring type's names, aliases, defaults, skips,
  predicates, hooks, field validators and D2+ privacy policy (a parent's
  `skipPrivate` never replaces a missing policy on the child). Only the
  enclosing record handles unknown keys; a `flattenable` child cannot declare
  its own unknown-key policy (`denyUnknownFields`/`onUnknownKeys`), whole
  conversion, whole-value codec or model validator.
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
- A `flattenable` child may contain explicit `case` sections (constructed once
  in its earliest active scope without Cartesian duplication across unrelated
  parent branches) or, in named formats, an `untagged` native sum
  (`{.serde(flattenable, untagged).}`). Do not flatten `Opt`, refs, pointers,
  transparent wrappers, externally/internally/adjacently tagged native sums,
  scalars, collections, opaque storage or unions; use an ordinary field
  instead. Private access follows the existing registration rules.

## Names

Each field has one canonical wire name, selected by priority: explicit
`renamed`, else the owner's `renameAll` style, else the declared field name.
Directional `{.serialize.}` / `{.deserialize.}` models can override a single
direction with `renameSerialize("new")` or `renameDeserialize("old")`.

Field settings override record settings. `aliases(...)` adds exact input
spellings alongside the canonical name; it does **not** replace `renameAll`,
does **not** implicitly add the original Nim field name, and can be combined
with `renamed` or `renameDeserialize`. Duplicate spellings on the same field
are collapsed, and every accepted spelling shares one presence flag. Matching
is exact and case-sensitive. Collisions across different fields, `skipped`
fields, internal tags, aliases, flattened leaves, and branches of one flat
frame are rejected at analysis time with both source declarations. Paired
`{.serde.}` models reject asymmetric output-only renames before I/O; separate
directional models allow asymmetry while enforcing uniqueness in each
direction.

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

Use `skipped` or `skipPrivate` for symmetric exclusion. The directional
variants and `skipSerializeIf` require named fields.

A field default overrides the record default. Without an explicit default or
`omitNone`, every active field — including bare `Opt[T]` (D1) — requires its
key on input (`missingField` when absent; explicit `null`/`nil` decodes `none`
and writing `none` keeps the key). Use `omitNone` on an ordinary named
`Opt[T]` field to omit outer `none` on write and restore outer `none` when the
key is absent (not allowed on positional layouts, selectors, `transparent`, or
with explicit defaults/skips). A skipped input field restores its default. A
default never recovers from malformed input or replaces an explicit `null`.
Pair conditional omission with a read default on separate directional models
when needed. A private field is not a secret unless you exclude it.

`defaultValue` accepts either no argument (implicit `system.default(T)`), a
literal, a named constant, or a simple enum member of a compatible type
(including an enum type alias such as `Choice.hard` or a module-qualified
constant/enum member such as `m.Limit` / `m.Mode.hard`). Expressions such as
`a + b`, calls with arguments, constructors, and lambdas are rejected with the
pragma location and a hint to extract a zero-argument function.

Use `defaultWith(make)` or `defaultWith(m.make[T])` to call a named
zero-argument factory in the declaring module once when restoring a missing or
excluded field. `defaultWith` is mutually exclusive with `defaultValue` on the
same declaration, and rejects type constructors, calls, operators, and lambdas.
Only a missing or excluded field evaluates its default. For a heterogeneous
record, put defaults on fields.

Names in `defaultValue`, `defaultWith`, and hooks resolve in the declaring
module (never the client), with `system` and `std/opt` available for type
arguments. A value named after the file cannot supply an extra argument.
A model-local proc variable shadows imported routines. Normal synchronization
rules for globals still apply. See [lookup tests](../tests/tlookup.nim) and
[default tests](../tests/tdefaults.nim).

An implicit default (`defaultValue` without arguments, `skipped`, or
`skipDeserializing`) always uses `system.default(T)` — closed against client
`default` overloads. To call a model-local `default` or factory, extract a
zero-argument function and use `defaultWith(make)`.

**Nested defaults:** Nimony fills omitted object fields at the construction
site. Even `system.default(Inner)` and `Inner()` can pick a client's
`default(bool)` for `Inner.flag`. This also affects bare `defaultValue`
on an `Inner` field. To fix construction in the model module, define
`func makeInner*(): Inner = default(Inner)` there and use
`defaultWith(makeInner)`. Use a non-generic function, not a template.
See the [model factory](../tests/callowner.nim) and [client test](../tests/tcallscope.nim).

An inherited field keeps its declaring module. See [local](../tests/tdefaultlocal.nim),
[type-only](../tests/tdefaultscope.nim), and [S10 binding](../tests/ts10binding.nim) tests.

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

See the [hook signatures](../src/sersir/plugin/markers.nim) for `serializeWith`,
`deserializeWith`, `deserWith` and `onUnknownKeys`.

A field hook handles exactly one **value**, not the key, separator or entire
message. Use `var S` / `var D` and declare `{.raises: SerdeFailure.}` if needed.
`deserWith` excludes both directional hooks. The model name is a string literal;
the key is a runtime string. The callback may return to skip or call
`reject(unknownField, message)` to fail.

Declare hooks and predicates beside the model. Functions, procedures and
templates can serve as hooks. Use a plain or backtick-quoted
name, optionally qualified by the declaring module. Explicit specializations
such as `skipSerializeIf(omit[int])` and `deserWith(Offset[Tag])` bind both
the head and its arguments. `deserializeWith(read)` calls `read(reader)`;
`deserializeWith(read[int])` calls `read[int](reader)`. No alternative call
is probed. Record and field options use the same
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
selects `false`. Evidence for two branches fails with `invalidValue` on the
second conflicting key. A single empty branch may serve as the fallback;
otherwise no evidence fails too.

Use one selector per branch. Each nonempty branch needs a direct, required,
unconditional key visible under the same name in both directions (a required
`Opt[T]` without a default or `omitNone` qualifies, because its key is always
present even for `null`; a sole `defaultValue`/`defaultWith`, `omitNone`,
`skipped`, or `skipSerializeIf` key does not). No other annotation may
share the inferred tag. Explicit tags support grouped labels and renaming;
do not skip or conditionally omit a selector. Under `skipPrivate`, export
its field or use `untagged`. A record default does not implicitly default
its selector.

## Boundaries

- See [model layouts](models.md) for native sums, generic parameters,
  inheritance, ordinary tags, nested cases and references. A required field
  does not need `default(T)`. A skipped input or bare `defaultValue` does.
- `skipSerializeIf`, directional exclusion and `untagged` require a named
  record format (`recordMode -> NamedLayout`). Positional formats reject those
  layouts at specialization time. Symmetric exclusion removes a slot in both
  directions.
- Discarding a value requires `skipValue(var reader)`. See the [shared decode limits](limits.md). Adapters set their
  own depth limits and must reject malformed skipped values.
