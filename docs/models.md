# Models and fields

Read a GitHub issue and print its author. Only declare the fields
you need.

```nim
import std/syncio
import sersir, sersir_json

type
  User {.deserialize.} = object
    login: string
  Issue {.deserialize.} = object
    user: User

let input = """{
  "number": 42,
  "title": "Fix search",
  "user": {"login": "octocat"}
}"""

try:
  let issue = fromJson(input, Issue)
  echo "@", issue.user.login
except SerdeFailure as failure:
  echo diagnostic(failure).message
```

Output: `@octocat`

Sersir reads `user.login` and skips `number` and `title`. Use
`{.deserialize.}` for input, `{.serialize.}` for output and `{.serde.}`
for both. Each nested object needs its own declaration or [codec](codecs.md).

| Task | Use |
|---|---|
| Accept old keys or supply defaults | [Model annotations](annotations.md) |
| Choose how to represent a variant | [Named sum layouts](#choose-a-named-sum-layout) |
| Read a selector after its payload | [Case objects](#case-objects-case-kind-k) |
| Share fields across models | [Generics and inheritance](#parameters-and-inheritance) |
| Expose a model from another module | [Registration and visibility](#registration-and-visibility) |

## Native sums (`case` without a selector)

A build can be queued, ready or failed. Each constructor carries the
fields its caller needs.

```nim
import sersir, sersir_json
import std/syncio

type Build {.serde.} = object
  case
  of Queued: discard
  of Ready: artifact: string
  of Failed: reason: string

try:
  echo toJson(Build.Ready(artifact: "app.zip"))
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

Output: `{"Ready":{"artifact":"app.zip"}}`

The default named layout has one outer key. Even `Queued()` has a payload
record, `{"Queued":{}}`. Shared fields before or after `case` go inside the
payload in declaration order. Unknown, extra or repeated outer keys fail
even when the payload accepts unknown fields.

Positional formats write a zero-based constructor index followed by the
payload fields. Each label in `of A, B:` gets a separate index. Inserting
or reordering labels changes the format.

### Choose a named sum layout

Add these options inside `serde(...)`, `serialize(...)` or
`deserialize(...)`. All rows below use `renameAll(CamelCase)`.

| Additional options | JSON for `Ready(artifact: "app.zip")` |
|---|---|
| Default external tag | `{"ready":{"artifact":"app.zip"}}` |
| `tag("state")` | `{"state":"ready","artifact":"app.zip"}` |
| `tag("state"), content("data")` | `{"state":"ready","data":{"artifact":"app.zip"}}` |
| `untagged` | `{"artifact":"app.zip"}` |

```nim
import sersir, sersir_json
import std/syncio

type Build {.serde(tag("state"), content("data"), renameAll(CamelCase)).} = object
  case
  of Queued: discard
  of Ready: artifact: string
  of Failed: reason: string

let input = """{"state":"ready","data":{"artifact":"app.zip"}}"""
try:
  case fromJson(input, Build)
  of Ready(file): echo file
  of Queued(): echo "Waiting"
  of Failed(reason): echo reason
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

Output: `app.zip`

- **Internal and adjacent tags come first.** The reader rejects an earlier
  key before reading its value. Repeated tags give `duplicateField`.
  Adjacent records require exactly the tag and the payload, in that order.
  A different second key gives `invalidValue` at that key.
- **Tag and content keys are literal.** Use distinct nonempty names.
  `renameAll` styles constructor and field names, leaving those keys alone.
  An internal tag reserves its key across aliases and flattened fields.
  Duplicate styled constructor names fail at compile time.
- **[Untagged sums](annotations.md#untagged)** need distinct field names.
  Shared fields cannot select a branch. One empty branch can be a fallback.
  A malformed known field fails in its own branch.
- **Paths follow the representation.** An invalid artifact is at
  `/ready/artifact`, `/artifact` or `/data/artifact`. The tag is at `/state`.

Internal, adjacent and untagged layouts require a named adapter. If a
model also has an explicit `case` section, put the native sum first.

## Case objects (`case kind: K`)

Use an explicit selector when the payload can appear before its tag.
Here `progress` arrives before `state`.

```nim
import sersir, sersir_json
import std/syncio

type
  Phase = enum queued, running, complete
  Job {.serde.} = object
    case phase {.renamed("state").}: Phase
    of queued: discard
    of running, complete: progress: int

try:
  let job = fromJson("""{"progress":75,"state":"running"}""", Job)
  echo toJson(job)
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

Output: `{"state":"running","progress":75}`

Use `bool` or a contiguous enum. The selector is required unless you
default it explicitly. An inactive field, such as `progress` on a queued
job, is an error. Nested and independent cases work. Many independent
selectors multiply the number of generated constructors.

- Enum values use their declared names or explicit string representations.
  A custom `$` has no effect. Duplicate spellings require a custom codec.
- Ranges such as `of running .. complete` expand to individual selectors.
  Use enum members or boolean literals as bounds. An `else` arm covers the
  remaining values. Each untagged branch needs a single selector.
- Positional formats write active selectors first, outermost first and in
  declaration order, then the remaining active fields.

## Parameters and inheritance

Share pagination metadata while varying the type of the items.

```nim
import sersir, sersir_json
import std/syncio

type
  Page {.serde.} = object of RootObj
    page: int
  Results[T] {.serde.} = object of Page
    items: seq[T]

try:
  let results = Results[int](page: 1, items: @[42, 43])
  echo toJson(results)
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

Output: `{"page":1,"items":[42,43]}`

Keep generic constraints and `static` parameters on the type. Each use
needs codecs for the concrete field types and adapter. A value root can
inherit from `RootObj` or use `{.inheritable.}`.

| When inheriting | Rule |
|---|---|
| Field order | Base fields come first. Names, aliases, defaults, hooks and visibility follow the declaring type. |
| Unknown keys | Set `denyUnknownFields` or `onUnknownKeys` on the type you decode. |
| Direction | A read-only or write-only base requires the same direction on the child. |
| Layout | Explicit `case` sections can be inherited. For a base with `with`, `transparent` or a native sum, use a nested field or a custom subtype codec. A base using `via(W)` may use its exact subtype as `W`. |

### References

A `ref object` is encoded by value. Passing `nil` to a non-optional
reference fails with `invalidValue`. Use `Opt[Node]` for a nullable wire
value. Use a sum for polymorphism. Dispatch is static and cyclic object
graphs are unsupported.

Required references need no default. For a missing or skipped non-nil
reference use `defaultWith(make)`, including under a record-wide
`defaultValue`. A factory, converter or field codec returning `nil` for a
non-nil field fails before validation. A field declared `nil Node` permits
a nullable result.

## Registration and visibility

Export the model and choose which private fields can appear in messages.

```nim
import sersir, sersir_json
import std/syncio

type Account* {.serde(skipPrivate).} = object
  login*: string
  cachedName: string

try:
  echo toJson(Account(login: "octocat", cachedName: "Octocat"))
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

Output: `{"login":"octocat"}`

- Import `sersir` where you declare or use a model. Clients can import
  just the outer type and their adapter alongside `sersir`. Export
  [hooks and referenced types](annotations.md#hooks-and-explicit-codecs)
  from the model module.
- Put one grouped marker first among custom type pragmas on the original
  declaration. Nimony 0.6.5 can drop later custom pragmas. An alias reuses
  its target's schema. For a foreign type or a specialization such as
  `Box[int]`, use a local nominal wrapper or an explicit codec.
- Each private field exposed through a public model needs `skipPrivate`
  on its declaring type, `skipped` on the field or `included` to keep it.
  `included` keeps the field private to callers. It applies only to
  unexported fields and cannot be combined with skips.
- This rule follows exported aliases, bases, generic arguments, nested
  fields and containers, flattened records and `via` types. A parent policy
  cannot replace a child's. Excluded fields do not expose their types.
  Private models used only in their own module need no visibility policy.
