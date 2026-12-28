# Model annotations

Accept an old field name and write the current spelling. Leave out an
optional biography when the response has none.

```nim
import sersir, sersir_json
import std/[opt, syncio]

type Profile {.serde(renameAll(SnakeCase)).} = object
  displayName {.aliases("name").}: string
  bio {.omitNone.}: Opt[string]

try:
  let profile = fromJson("""{"name":"Octocat"}""", Profile)
  echo toJson(profile)
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

Output: `{"display_name":"Octocat"}`

| I want to | Use |
|---|---|
| Accept an older key | [Names and aliases](#names) |
| Handle missing fields, nulls or private data | [Presence and visibility](#presence-and-visibility) |
| Remove a wrapper or expose nested fields | [Transparent wrappers and flat records](#transparent-wrappers-and-flat-records) |
| Reject or log extra keys | [Unknown keys](#unknown-keys) |
| Change one field's representation | [Hooks and explicit codecs](#hooks-and-explicit-codecs) |
| Identify a branch by its fields | [Untagged variants](#untagged) |

## Paired and directional declarations

Put one marker on the original type. Group all type options inside it.
Nimony 0.6.5 can drop custom type pragmas after the first. Field pragmas
are independent, including inside the selected arm of a generic `when`.

| Marker | Use | Options |
|---|---|---|
| `{.serde.}` | Read and write the same layout | Shared names, aliases, defaults, `omitNone`, `skipped` and `skipPrivate` |
| `{.serialize.}` | Write a request | `renameSerialize`, `skipSerializing`, `skipPrivateSerializing` and `skipSerializeIf` |
| `{.deserialize.}` | Read a response | `renameDeserialize`, `skipDeserializing` and `skipPrivateDeserializing` |

For a partial update, omit an empty title from the outgoing request.

```nim
import sersir, sersir_json
import std/syncio

func empty(text: string): bool = text.len == 0

type Update {.serialize.} = object
  title {.skipSerializeIf(empty).}: string
  state: string

try:
  echo toJson(Update(title: "", state: "closed"))
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

Output: `{"state":"closed"}`

The predicate runs once per active field. If request and response rules
differ, use separate types. A paired declaration rejects directional
options and one-way children, even inside `seq[Child]`. Sersir checks the
[paired schema](design.md#paired-schema-boundary) when you instantiate a
codec. Test both directions for every adapter, especially with manual
overloads whose behavior only your application can verify.

## Names

A field's `renamed("key")` takes precedence over `renameAll(style)`.
Otherwise the declared field name is used. A directional rename overrides
the name for that direction. Field names accept a literal or a style.

`aliases("old", "older")` adds exact, case-sensitive input spellings.
It works alongside `renamed` or `renameDeserialize`. After a rename, add
the original spelling explicitly if clients still send it.

- Repeating the same spelling in one declaration has no effect. Sending
  two spellings for one field gives `duplicateField` at the second key.
- Collisions across fields, aliases, skipped keys, inherited or flattened
  fields, internal tags and branches in a shared record fail at compile time.

`renameAll` splits ASCII capitals, underscores and hyphens. It has no
special acronym rules.

| Style | `firstName` | Style | `firstName` |
|---|---|---|---|
| `CamelCase` | `firstName` | `PascalCase` | `FirstName` |
| `CobolCase` | `FIRST-NAME` | `TrainCase` | `First-Name` |
| `KebabCase` | `first-name` | `PathCase` | `first/name` |
| `SnakeCase` | `first_name` | `UpperSnakeCase` | `FIRST_NAME` |
| `PlainCase` | `first name` | | |

## Presence and visibility

The `assignee` key is required and can be null. The `reviewer` key may be
absent. Missing priority and label fields get defaults.

```nim
import sersir, sersir_json
import std/[opt, syncio]

func initialLabels(): seq[string] = @["triage"]

type Ticket {.serde.} = object
  assignee: Opt[string]
  reviewer {.omitNone.}: Opt[string]
  priority {.defaultValue: "normal".}: string
  labels {.defaultWith(initialLabels).}: seq[string]

try:
  let ticket = fromJson("""{"assignee":null}""", Ticket)
  echo toJson(ticket)
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

Output: `{"assignee":null,"priority":"normal","labels":["triage"]}`

| Field | Key missing | Key present |
|---|---|---|
| Required, including `Opt[T]` | `missingField` | Decode the value. For `Opt[T]`, null means `none` and writing `none` keeps the key. |
| `omitNone` | Restore outer `none` | Decode the option. Omit outer `none` on write. |
| `defaultValue` or `defaultWith` | Restore the default | Decode normally, including explicit nulls. Malformed input still fails. |
| `skipped` | Restore the default | Validate and skip the input. Omit the field on write. |

Use `omitNone` on an ordinary named `Opt[T]` field. It cannot be a
selector or the value of a transparent wrapper. Leave defaults and skips
off that field.

For `Opt[Opt[T]]`, JSON and MessagePack reject `some(none)` with
`unsupportedValue` because both levels share one null. Sersir Postcard
keeps the presence flags separate.

### Defaults

- A field default overrides the record default. Bare `defaultValue` and
  implicit defaults for skipped fields call `system.default(T)`. Required
  fields need no default.
- `defaultValue` accepts literals, named constants and enum members,
  including names like `m.Limit` and `m.Mode.hard`. For a computed value
  use a named zero-argument function with `defaultWith(make)` or
  `defaultWith(m.make[T])`. It runs once per missing or excluded field.
  Choose one default per declaration.
- Keep calls, arithmetic, constructors and lambdas inside the factory.
  For nested objects, Nimony may resolve defaults for omitted members
  in the client module. To fix construction in the model module, define
  `func makeInner*(): Inner = default(Inner)` there and use
  `defaultWith(makeInner)`. Use a non-generic function.

### Private fields

Choose `skipPrivate` on the declaring type, `skipped` on a field or
`included` to keep a private field in messages. Local private fields
participate by default. See [registration and visibility](models.md#registration-and-visibility)
for exported and nested models.

## Transparent wrappers and flat records

Keep a typed ID and a shared header in memory while exposing just `id` and
`title` in the document.

```nim
import sersir, sersir_json
import std/syncio

type
  Id {.serde(transparent).} = object
    value: int
  Header {.serde(flattenable).} = object
    id: Id
  Issue {.serde.} = object
    header {.flatten.}: Header
    title: string

try:
  let issue = fromJson("""{"id":42,"title":"Fix search"}""", Issue)
  echo issue.header.id.value
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

Output: `42`

The path for a bad ID is `/id`. Neither `header` nor `value` adds a key,
a positional slot or a path segment.

### Wrap one value with `transparent`

- Use a non-variant object or non-nil `ref object`. Exactly one field,
  including inherited fields, participates per direction. A paired model
  uses the same field both ways. Excluded fields get their defaults.
- The field uses its usual codec, including for a list, record, option
  or variant. A nullable wrapped value still requires its enclosing key.
  For a missing key use `Opt[Id]` with `omitNone` or an explicit default.
- Leave out record naming, aliases, conditional omission, flattening and
  unknown-key policies. Defaults apply only to excluded inputs.
- `Box[Box[int]]` is finite. A transparent cycle such as `A → Box[A] → A`
  fails at compile time. See [recursive conversions](conversions.md#recursive-conversions)
  for nullable chains.

### Insert fields with `flatten`

Mark the child `flattenable` and the parent field `flatten`. Only `included`
on a private field can accompany `flatten`.

| Concern | Rule |
|---|---|
| Structure | Insert the concrete value object's fields at that position, base first. Nested flattening works. A value object may inherit from a reference base. |
| Codecs | Flattening uses the child structure directly. A whole-child overload applies only to ordinary nested fields. Individual fields keep their codecs. |
| Field policies | Each field retains its declaring type's names, aliases, defaults, skips, predicates, hooks, validators and visibility. Missing required fields fail even if the parent has defaults. |
| Child policies | The parent alone handles unknown keys. A flattenable child cannot declare a whole-model validator, conversion, codec or unknown-key policy. |
| Variants | Only active branches construct the child, even when empty. Explicit `case` sections work, as do `flattenable, untagged` native sums in named formats. |

All exposed keys share one namespace, even across mutually exclusive
branches. Read names include aliases and skipped keys. Write names include
conditionally emitted fields. Positional formats concatenate the fields.

Use an ordinary field for `Opt`, references, pointers, transparent wrappers,
tagged native sums, scalars, collections, opaque storage or unions.

## Unknown keys

By default named readers skip unknown values. Choose
`denyUnknownFields` to reject them with `unknownField` or
`onUnknownKeys(report)` to inspect each unknown key before skipping.

```nim
import sersir, sersir_json
import std/syncio

proc report(key: string) = echo key

type Issue {.deserialize(onUnknownKeys(report)).} = object
  number: int

try:
  discard fromJson("""{"number":42,"milestone":null}""", Issue)
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

Output: `milestone`

The callback receives the key once. Return to skip its value or call
`reject(unknownField, message)` to stop before reading it. The two
policies are mutually exclusive. Skipped fields are known, even in strict
mode. Repeating one gives `duplicateField` without calling the hook.

## Validation and conversions

Use [`validate(check)` or `via(W)`](conversions.md) to check a value or
convert it through a supported type.

## Hooks and explicit codecs

Attach `with(C)` to one field or model. The [legacy flag example](../examples/legacy_flag.nim)
reads and writes `"Y"` and `"N"` for a single boolean.

| Direction | Overload for a nominal codec tag `C` |
|---|---|
| Write | `serialize(s, x, C)` |
| Read | `deserialize(d, T, C): T` |

The third argument is `typedesc[C]`. Pass the adapter as `var` and handle
one value. The surrounding record handles keys and separators. Only the
active direction needs an overload. See [Write a codec](codecs.md).

- Declare hooks, predicates and factories beside the model. Plain,
  backtick-quoted, module-qualified and specialized names such as
  `skipSerializeIf(omit[int])` and `with(Offset[Tag])` work. Settings bind
  in the declaring module, including inherited fields. A local procedure
  variable shadows an imported routine.
- Export hooks, providers and referenced types for clients. Re-export
  foreign types used by `with` or `via`. Qualify `with(codecs.Id)` with the
  defining module's name or export a type alias for a local import alias.
- System types and `Opt` are available automatically. For
  `via(Table[string, int])` re-export `Table` and import `sersir/maps`
  where you encode or decode.

## `untagged`

Infer a branch from its fields. Put `untagged` on a boolean or contiguous
enum selector, or inside the type marker for a [native sum](models.md#choose-a-named-sum-layout).

```nim
import sersir, sersir_json
import std/syncio

type Answer {.serde.} = object
  case success {.untagged.}: bool
  of true: value: int
  of false: error: string

try:
  let answer = fromJson("""{"value":42}""", Answer)
  if answer.success:
    echo answer.value
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

Output: `42`

- Use one selector per branch. Each nonempty branch needs its own direct,
  required, unconditional key with the same spelling in both directions.
  A required `Opt[T]` qualifies even for null. A defaulted, skipped,
  conditional or `omitNone` field alone cannot identify a branch.
- One empty branch can be a fallback. Without it, missing evidence fails.
  Keys for two branches give `invalidValue` at the second conflicting key.
- The inferred selector's name is reserved. Sending `success` fails with
  `invalidValue` before its value is read, even if it matches the branch.
  Keep other annotations off an inferred selector. Explicit selectors may
  group labels and use renames, but cannot be skipped or conditionally
  omitted. Under `skipPrivate`, export the selector or use `untagged`.
  A record default never supplies a selector.

## Boundaries

Directional skips, `skipSerializeIf`, `omitNone` and `untagged` require
named records. Symmetric exclusion removes a positional slot in both
directions. Skipping a value requires adapter support for `skipValue`
or fails with `unsupportedValue`. [Decode limits](limits.md) apply to
skipped content too.
