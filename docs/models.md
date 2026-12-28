# Models and wire layouts

Define ordinary Nimony types. Import `sersir` wherever you declare or use
models. Put a single grouped owner marker (`{.serde(...).}`,
`{.serialize(...).}`, or `{.deserialize(...).}`) on each type declaration;
it supports generic parameters, inheritance, sums and non-nil `ref object`
models (passing `nil` without explicit optionality such as `Opt[T]` fails with
`invalidValue`). The following [Packed](../tests/packed.nim) example needs
`--path:tests`.

```nim
import sersir
import std/assertions

type
  Outcome[T, E] {.serde.} = object
    case
    of Pending: discard
    of Ready: data: T
    of Failed: reason: E
  Header[Id: SomeSignedInt] {.serde.} = object of RootObj
    id: Id
  Reply[T] {.serde.} = object of Header[int]
    outcome: Outcome[T, string]
from packed import reader
let wire = [7'u8, 1, 5, 104, 101, 108, 108, 111]
var d = reader(wire)
try:
  let r = decode(d, Reply[string])
  case r.outcome
  of Ready(data): assert data == "hello"
  else: assert false
except SerdeFailure as e: panic diagnostic(e).message
```

## Native sums: `case` without a selector

| Constructor | Named record (illustrative) | Positional (Packed, hex) |
|---|---|---|
| `Pending()` | `{"Pending":{}}` | `00` |
| `Ready(data: "hi")` | `{"Ready":{"data":"hi"}}` | `01 02 68 69` |
| `Failed(reason: "x")` | `{"Failed":{"reason":"x"}}` | `02 01 78` |

- One external tag, then one payload record. Shared fields before **and**
  after `case` live in that record, in declaration order. Unit cases still
  have a record. Each label of `of A, B:` has a distinct tag.
- `renameAll` styles constructor names and field names. Identical styled
  tags fail at build time. Field annotations apply within each layout.
- Named adapters require exactly one outer key. Unknown, extra and duplicate tags
  fail, even if payloads ignore unknown fields. Paths include the tag,
  e.g. `/outcome/Ready/data`.
- A positional tag is a zero-based **declaration index** via `writeInt` /
  `readInt`. Reordering or inserting constructors changes the wire format.
- The writer matches the active constructor by symbol. The reader selects
  the layout before decoding. No speculative payload reads.

### Choose a named sum layout

For a native `case`, choose the representation on the type. The default
stays external. Put `tag` and `content` inside the grouped owner marker
(`{.serde(...).}`, `{.serialize(...).}`, or `{.deserialize(...).}`) so they
never shadow adapter procedures. For round trips,
each emitted field name must select its own field and branch on input.
This table uses `renameAll(CamelCase)` throughout.

| Options | Wire for `Circle(radius: 10)` | How the reader selects a constructor |
|---|---|---|
| None beyond naming | `{"circle":{"radius":10}}` | One constructor key |
| `tag("type")` | `{"type":"circle","radius":10}` | First field, then the rest of the same record |
| `tag("type"), content("data")` | `{"type":"circle","data":{"radius":10}}` | First field, then one payload record |
| `untagged` | `{"radius":10}` | Disjoint field names |

```nim
import sersir, sersir_json
import std/assertions

type Shape {.serde(tag("type"), content("data"), renameAll(CamelCase)).} = object
  case
  of Circle: radius: int
  of Point: discard

try:
  let shape = fromJson("""{"type":"circle","data":{"radius":10}}""", Shape)
  case shape
  of Circle(r): assert r == 10
  of Point(): assert false
  assert toJson(Shape.Point()) == """{"type":"point","data":{}}"""
except SerdeFailure as failure:
  panic diagnostic(failure).message
```

- **Internal and adjacent** layouts require the tag **first**. Its value
  is the styled constructor name. The reader rejects an earlier key before
  consuming its value, reports duplicate tags as `duplicateField`, and
  reports an unexpected adjacent payload key as `invalidValue` on that key
  without skipping it. Use an [explicit selector](#case-objects-case-kind-k)
  for an unordered internal tag. The new options require `NamedLayout`
  and reject positional formats at specialization time.
- With both kinds of `case` in one object, put the native sum before any
  explicit `case` section (ordinary shared fields may appear before or after
  the native `case`). Nimony `e5cbbd77` checks only the first `case` for
  named constructors.
- Use distinct, nonempty string literals for `tag` and `content`. Naming
  styles leave these keys unchanged. An internal tag reserves its key
  across aliases and flattened fields. An adjacent envelope has exactly
  two keys, in order. Even a unit constructor carries a payload record.
  Shared fields and unknown-key policy belong to the payload.
- **Untagged** sums use the [same evidence rules](annotations.md#untagged)
  as inferred selectors. Each branch has its own field spellings and one
  constructor. Shared fields provide no evidence. At most one empty branch
  can serve as the fallback. Conflicting evidence always gives
  `invalidValue` on the second conflicting key, and a malformed value on a
  known branch fails on that key without falling back. With no evidence the
  reader needs a fallback.
- Error paths follow wire keys. For the circle above, a bad tag is at
  `/type`. A bad radius is at `/data/radius` for the adjacent layout and
  `/radius` for internal and untagged layouts.

See the [layout tests](../tests/tsumlayouts.nim) for grouped owner markers,
flattened payloads, defaults, aliases and malformed input.

## Case objects: `case kind: K`

```nim
import sersir

type
  Phase = enum idle, running, complete
  Job[T] {.serde.} = object
    case phase {.renamed("state").}: Phase
    of idle: discard
    of running, complete: payload: T
```

`{"payload":7,"state":"running"}` and `{"state":"running","payload":7}`
both decode to `Job[int](phase: running, payload: 7)`. The selector is a
normal required field unless explicitly defaulted. Use a boolean or a contiguous enum (`OrdinalEnum`). Default enum serialization
uses each member's explicit string representation (or exact declared identifier
when none is given), not ordinals; it ignores custom `$` overloads and rejects
duplicate string representations at compile time (define an explicit enum codec
when custom formatting or non-injective mappings are needed). An `else` arm
covers the remaining boolean or enum values. A range such as `of running .. complete`
expands to the individual selectors before counting constructors and completing
the `else` arm. Use boolean literals or enum members as bounds. An `untagged`
branch still requires exactly one selector.

The named reader stages fields until all selectors are known. Inactive
fields are errors, not unknown keys. Nested and independent cases work;
the generator emits a constructor per reachable combination of selectors.
Many independent cases multiply generated code size. Use nested models
instead of a large product of flags.

Positional writers prefix **active selectors only**, outer first, in
source order. Then comes the dense record of remaining active fields.
The reader resolves selectors before computing the record width. For
`running` and `7`, Packed writes `07 72 75 6e 6e 69 6e 67 07`.
[Untagged inference](annotations.md#untagged) needs names and rejects Packed.

## Parameters and inheritance

- Keep type parameters, constraints and `static` parameters on the model.
  Generated overloads specialize at the use site. Fields need codecs for
  that concrete adapter, not a universal constraint on the model.
- Bases can live in other modules. Use `object of RootObj` or `{.inheritable.}`
  for a value root. Nimony resolves parent arguments through every level,
  including nested types such as `seq[T]`.
- Fields flatten base first. Field names, defaults, hooks and visibility
  follow the **declaring** type. Collisions include inherited aliases.
  `denyUnknownFields` or `onUnknownKeys` belongs to the decoded type, not each ancestor.
- A one-way base requires a subtype with the same direction. A standalone
  `flattenable` marker grants structural access only for a `flatten` field.
  Private fields inherited from another module need a matching owner marker.
- A base with `with`, `transparent` or a native sum requires a nested field
  or an explicit codec on the subtype. Explicit `case` sections can be inherited.
  For `via(W)` on a base, the exact wire type `W` may itself be the subtype.
  See the [subtype conversion](../tests/tconvert.nim).
- For an implicitly restored non-nil reference, supply `defaultWith(make)`
  on the field. This includes skipped fields and fields subject to a bare
  `defaultValue` on the record. A required field needs no factory.
  Generated readers reject a `nil` result for a non-nil reference from a
  factory, converter or custom field codec before invoking its validator.
  A `nil Node` field permits a nullable result. Use `Opt[Node]` to represent
  absence on the wire.
- Dispatch is static. No runtime subtype tag, identity table or cycle
  detection. Use closed sums for polymorphism. Finite non-nil `ref object`
  values encode by value; serializing `nil` without explicit optionality (such
  as `Opt[T]`) fails with `SerdeFailure(kind: invalidValue)` instead of
  emitting an empty object or dereferencing `nil`. Do not pass cyclic graphs.

## Registration and visibility

For a hand-written representation of one value, see [Write a codec](codecs.md).

- Put a single owner marker (`serde`, `serialize` or `deserialize`) on the
  original type declaration. Aliases (`Alias = Payload`) reuse the target's
  schema without separate registration and reject visible Sersir policies with
  the alias symbol and pragma location. Foreign pragmas with the same spelling
  keep their own module owner and are ignored.
  - **Compiler erasure limit (Nimony 0.6.5):** Nimony drops custom type pragmas
    after the first (`{.foreignTag, serde.}` or
    `{.foreignTag, renameAll(SnakeCase).}`) and resolves type aliases
    (`Alias = Payload`, `BoxAlias[T] = Box[T]`) to their target before plugin
    instantiation. Sersir never applies an erased alias policy (aliases of
    unmarked types or `ref Target` remain unserializable, and aliases of marked
    types retain the owner's schema unchanged); always put a single grouped
    Sersir marker as the only (or first) custom type pragma on the original
    declaration.
  External modules cannot register foreign types or generic specializations
  (`Box[int]`); use a local nominal wrapper or an explicit custom codec instead.
  Separate nominal `ref object` declarations remain distinct from value objects.
- **Public privacy boundary (D2 / D2+):** Every unexported field on a public
  boundary — exported models (including `ref object` before `.Obj` and exported
  generics via their declaration head), private bases of public children,
  flattened children, exported aliases used externally, and marked nested types
  reached through non-excluded structural edges (`seq`, `Opt`, `array`, `tuple`,
  `Table`, generics) or `via(W)` wire types — requires an explicit owner policy: `skipPrivate` on the
  owner type, `skipped` on the field, or `included` on the private field.
  `included` applies only to private fields and cannot be combined with skip
  annotations. A parent policy never replaces a child owner's policy; completely
  excluded edges do not publish the child. Local use of an unexported type
  inside its declaring module does not require a policy and never caches local
  permission for public boundaries.
- Policy and access are checked separately: `included` lets the owner's codec
  read and construct the private field across modules without exporting the
  field to clients.
- For marked models, importing the outer type and `sersir` suffices for nested
  types and constructors. Declare and export
  [hooks](annotations.md#hooks-and-explicit-codecs) in the module that owns the
  annotated field.

[Wire tests](../tests/tmodels.nim) · [Cross-module fixture](../tests/sumtypes.nim)
