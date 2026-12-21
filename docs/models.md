# Models and wire layouts

Use `import sersir/derive`. Put a hierarchy in **one** `serde:` block. The
plugin derives each declared object, including non-nil `ref object` types.
The plain `deriveSerde(T)` template is for flat, defaultable records.
Examples using Packed need `--path:tests`. On 0.6.5 put plugin-generated
models in a separate module if a user procedure signature needs the type:
a same-module procedure can report `undeclared identifier` for that type.

```nim
import sersir/derive
import std/assertions

serde:
  type
    Outcome[T, E] = object
      case
      of Pending: discard
      of Ready: data: T
      of Failed: reason: E
    Header[Id: SomeSignedInt] = object of RootObj
      id: Id
    Reply[T] = object of Header[int]
      outcome: Outcome[T, string]

from packed import reader
let wire = [7'u8, 1, 5, 104, 101, 108, 108, 111]
var d = reader(wire)
case decode(d, Reply[string])
of Ok(r):
  case r.outcome
  of Ready(data): assert data == "hello"
  else: assert false
of Err(e): assert false, e.message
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
- The writer matches the active constructor in the defining module. The
  reader selects the layout before decoding. No speculative payload reads.

## Case objects: `case kind: K`

```nim
import sersir/derive

serde:
  type
    Phase = enum idle, running, complete
    Job[T] = object
      case phase {.renamed("state").}: Phase
      of idle: discard
      of running, complete: payload: T
```

`{"payload":7,"state":"running"}` and `{"state":"running","payload":7}`
both decode to `Job[int](phase: running, payload: 7)`. The selector is a
normal required field unless explicitly defaulted. Use a boolean or a
contiguous enum (`OrdinalEnum`). Enum values use their `$` strings, not
ordinals. For `else`, use `bool` or declare the enum in the same block.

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
- A base may be `RootObj` or an object in this block. Use `object of RootObj`
  or `{.inheritable.}` for a value root. The plugin resolves parent arguments
  through every level, including nested types such as `seq[T]`.
- Fields flatten base first. Field names, defaults, hooks and visibility
  follow the **declaring** type. Collisions include inherited aliases.
  `onUnknownKeys` belongs to the decoded type, not each ancestor.
- Dispatch is static. No runtime subtype tag, identity table or cycle
  detection. Use closed sums for polymorphism. Non-nil references encode
  finite trees by value; use `Opt[T]` for absence. Do not pass cyclic graphs.
- Importing only the outer type is enough. Put aliases of generated types
  in the importing module. In Nimony 0.6.5 a same-block alias of a generic
  sum can pass `check` and lose its selector symbol during code generation.
  The plugin rejects aliases rather than triggering that compiler failure.

[Wire tests](../tests/tmodels.nim) · [Cross-module fixture](../tests/sumtypes.nim)
