# Models and wire layouts

Define ordinary Nimony types. Import `sersir` wherever you register or use
models. Mark your own types or register existing ones explicitly. Both
support generic parameters, inheritance, sums and non-nil references. The
following [Packed](../tests/packed.nim) example needs `--path:tests`.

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
normal required field unless explicitly defaulted. Use a boolean or a
contiguous enum (`OrdinalEnum`). Enum values use their `$` strings, not
ordinals. An `else` arm covers the remaining boolean or enum values.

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
- Dispatch is static. No runtime subtype tag, identity table or cycle
  detection. Use closed sums for polymorphism. Non-nil references encode
  finite trees by value; use `Opt[T]` for absence. Do not pass cyclic graphs.

## Registration and visibility

- `deriveSerde(A, B, Box)` registers two types and all specializations of
  `Box`. Use `deriveSerde(Box[int])` instead to select one specialization.
  The directional forms accept the same arguments. Register a given type
  and direction once. A family overlaps every instance; distinct instances
  can coexist. `Alias = Payload` shares the registration of `Payload`;
  `Link = ref Payload` needs its own registration but uses `Payload`'s fields
  and layout. Explicit registration rejects `transparent` on either kind
  of alias, including generic specializations. Annotate the target object
  or declare a new wrapper for a different layout. For `Link[T] = ref Val[T]`,
  `deriveSerde(Link[int])` is independent of a marker on `Val[T]` and does
  not register `Link[bool]`. A generic `ref object` supports family
  registration. For a generic alias such as
  `Narrow[V] = ref Both[int, V]`, register concrete types (`Narrow[int]`)
  to avoid covering unrelated arguments. Keep the registering module in
  scope. Duplicate explicit registrations are checked within it.
- Register in the declaring module to include private fields. Explicit
  registration of a third-party type cannot grant access to hidden fields.
  A writer can omit such fields with `skipPrivate` or `skipSerializing`.
  It still needs access to branch selectors. A reader constructs the object,
  including skipped fields. An external base must authorize access to any
  private fields needed in that direction.
- For marked models, importing the outer type and `sersir` suffices for nested
  types and constructors. Declare and export [hooks](annotations.md#hooks)
  in the module that owns the annotated field.

[Wire tests](../tests/tmodels.nim) · [Cross-module fixture](../tests/sumtypes.nim)
