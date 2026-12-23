# Sersir Protocol 2

A model overload reads or writes **one value**. An adapter owns syntax, cursor,
framing, limits and storage. Generic calls resolve statically in Nimony. No
visitor hierarchy, format switch, global registry or compulsory allocation.

## Compatibility boundary

See the [1.0 guide](release.md) for supported imports, ownership
exceptions and wire compatibility.

`SersirProtocolVersion` is the integer **2**. It versions the source contract,
not the compiler, binary ABI, a package release or an encoded payload. Nothing
inserts this number into messages. [Check the version](../src/sersir/protocol.nim)
at adapter import, not just in tests. Bind `encode`, `decode`,
`decodeBorrowed`, `readSeries` and `writeSeries` before passing models or
callback state. In Nimony even a type-only import can bring competing
operations into lookup. Explicit type parameters alone do not close a call.
Use a private identity template like [closed](../src/sersir/dispatch.nim) on
the specialization, e.g. `closed(decode[Reader, T])(d, T)`. Keep `serialize`,
`deserialize` and adapter events (including finalizers) open.

Within this version:

- Keep the signatures and call order of the four base concepts, model
  overloads, `FieldKey`, diagnostics and the complete-message boundary.
- Keep existing capability semantics. Add a capability only with an opt-in
  contract and an unchanged fallback for existing adapters. Do not silently
  reinterpret a method, change a path or add a required hook.
- Bump the protocol before incompatible changes. Test reader and writer
  independently with [conformance fixtures](conformance.md).

`sersir/derive`, `sersir/layout`, generated symbols and `sersir/plugin/*` are implementation
details. Borrowed document APIs are experimental. A model or adapter change
can still break wire compatibility: field order, aliases, sum tags, numeric
ranges and limits must be tested separately. Version a persistent wire format
at its own boundary.

## Replaceable parts

| Module | Responsibility | Replace without changing |
|---|---|---|
| [errors](../src/sersir/errors.nim) | Failure channel, owned diagnostics, paths | Wire layout |
| [protocol](../src/sersir/protocol.nim) | Structural concepts, field events | Model declarations |
| [numbers](../src/sersir/numbers.nim), [codecs](../src/sersir/codecs.nim) | Scalars, options, collections, scoped reads | Framing and I/O |
| [core](../src/sersir/core.nim) | One message → value or `SerdeFailure` | Nested codecs |
| [borrow](../src/sersir/borrow.nim), [binary](../src/sersir/binary.nim) | One input borrow, checked spans and byte-backed text | Owned decoding |
| [derive](../src/sersir/derive.nim) | Type markers, explicit registration | Schema and code generation |
| [layout](../src/sersir/layout.nim) | Generated slots, variant and capability helpers | Schema analysis |
| [keys](../src/sersir/keys.nim), [series](../src/sersir/series.nim), [maps](../src/sersir/maps.nim) | Optional extensions | Baseline adapter contract |

`protocol` imports only `errors`. `core` adds codecs and message boundaries.
`sersir` exposes the model API, `core` and `borrow`. The NIF plugin runs
at compile time. Neither the core nor generated code imports an adapter.
A format package imports Sersir, not another format. Keep file handles,
stream buffers, text policies and concrete entry points in that package.

See the [public imports](release.md#choose-a-boundary) for the supported API.
`derive` exports two predicates for generic concept lookup, excluded from the
facade. Generated skeletons bind implementation symbols at definition time;
ordinary value codecs and adapter operations use open overload resolution.
An explicit `deserWith` selects both the witness and its operations in the
model module. See [hooks](annotations.md#hooks).

## Implement a model

Declare overloads beside the nominal type. Clients importing `sersir` can
import the type without naming its overloads. Tested with [UserId](../tests/models.nim) and [sums](../tests/sumtypes.nim).

See the [manual codec example](../src/sersir/core.nim) for a `distinct` ID.

Pass adapters as `var`. Do not call `encode`, `decode` or `finish*` inside
a field hook. Call `serialize` / `deserialize` exactly once per child. A
`distinct` type needs an explicit representation. There is no catch-all
object codec that might expose unregistered private fields.

## Implement an adapter

The [concept declarations](../src/sersir/protocol.nim) are normative. Export
procedures beside the adapter type; use `raises: SerdeFailure` or a subset.

| Value | `Serializer` | `Deserializer` |
|---|---|---|
| Scalar | `writeBool`, `writeInt(int64)`, `writeString` | `readBool`, `readInt`, `readString` |
| `Opt[T]` | `writePresence(present)` then one child iff present | `readPresence()` then one child iff true |
| Sequence | `beginSeq(count)`, `writeElement(i)` + child, `endSeq()` | `openSeq()` → count, `nextElement(i, count)` + child, `closeSeq()` |
| Record | `beginRecord(count)`, `writeField(i, name)` + child, `endRecord()` | `openRecord()`, `nextField(i, count)` + child, `closeRecord()` |

Write counts are exact. Indices start at zero. A sequence reader may return
`UnknownCount` (`-1`) for an unknown count. The required `nextElement` and
`nextField` operations consume framing, **never** the child.
Return `false` or `NoField()` at end, including for empty containers. The
caller probes once past the last child, then calls `close*` to validate the
terminator. `openSeq` and `openMap` return no other negative counts.
Named records use `ByName`, not the caller's field count. Positional records
use `ByIndex` and the active layout width. Never assume a count supplied by
untrusted input is a safe allocation size.

Only complete messages require `Encoder[Output]` (`finishWrite(): Output`)
or `Decoder` (`finishRead()` validates the tail). `encode` / `decode` return
`Output` / `T` and declare `{.raises: SerdeFailure.}`. For a streaming
writer `Output` may be a byte count. Discard an adapter after failure: bytes
and consumer side effects cannot be rolled back.

### Optional capabilities

The [protocol reference](../src/sersir/protocol.nim) lists the optional
operations and their fallbacks. Specialization selects them at compile time.
Both directions must agree on layout, including native byte strings.
`readTextSpan` and `readByteSpan` return offsets into the exact input of
`decodeBorrowed`; reject unavailable or transformed data. Never mark a peek
with `framedPresence` (see [recursive options](#structural-annotations)).

### Native maps

Records describe schema fields. Maps describe key/value pairs. Neither implies
support for the other. The optional `MapSerializer` and `MapDeserializer`
concepts extend the baseline without changing existing adapters.

| Step | Write | Read |
|---|---|---|
| Start | `beginMap(pairCount)` | `n = openMap()` (pair count or `-1`) |
| Key | `writeKey(i)` then serialize `K` | `nextKey(i, n)` then deserialize `K` if true |
| Value | `writeValue(i)` then serialize `V` | `nextValue(i)` then deserialize `V` |
| End | `endMap()` | `closeMap()` after `nextKey` returns false |

Both children are ordinary values. Framing hooks never read or write a child.
Indices count **pairs**, starting at zero. A named object key remains a string,
even on adapters whose maps accept other types. See the [framing test](../tests/tmaps.nim).

### Generated key dispatch

Implement `nextKnownField` **only** on named readers. It receives the same
index as `nextField` and a byte-sorted, unique `openArray[string]` of accepted
spellings. Consume the key and separator once. Use `matchField(slice, names)`
from `sersir/keys` or an equivalent lookup:

- `NoField()` ends the record.
- `ByIndex(i)` means **spelling index**, not field ordinal, for this hook only.
  The generator checks bounds, maps aliases to one slot and preserves the
  actual spelling for diagnostics. A skipped spelling bypasses `onUnknownKeys`.
- `ByName(name)` carries an owned unknown name for diagnostics and hooks.

No key borrow crosses a cursor mutation. Decoding an escaped name, handling
an unknown name or building a dynamic map can still allocate. The portable
fallback uses a generated string `case`. See [named fixtures](../tests/named.nim).

### Optional schema plans

For derived fields, including constructor, tag and content keys, the writer
may implement `writeStaticField(index, key)` with a `static[string]` name.
It must behave like `writeField` at that exact point, including failures.
Only the name is static: a predicate or variant can change which key is
first. Dynamic maps and manually written codecs still use their ordinary
operations. No wire bytes are generated by Sersir.

A named reader may implement `nextPlannedField(index, names, expected, plan,
canSkip, unknown): int` instead of `nextKnownField`. The arguments after
`index` are the sorted `openArray[string]`, a spelling hint (`int`),
an opaque `openArray[int]` plan, a `bool` and a `var string`. The reader
must consume the same framing and charge the same budgets as `nextField`.
Return one of:

- A nonnegative spelling index. The generator checks it before indexing.
- `PlanEnd` at the terminator, or `PlanUnknown` with an owned `unknown`
  and the value still unread.
- Only if `canSkip`, `PlanSkipped` after consuming an **unknown** key and
  its complete value. Prepend the actual key if skipping the value fails.
  The generator counts the item once. Strict schemas, unknown-key hooks and
  internal tags never allow this shortcut. Known ignored fields must still
  reach duplicate detection.

`expected`, if nonnegative, is a spelling index for a
possible next key consisting of ASCII letters, digits, dot, dash or underscore.
Use it only after an exact wire comparison. A miss must work at the same
cursor position. After any hit, even on an alias or after a skipped key,
the hint resumes at the next slot in declaration order. Use
`plannedIndex(key, names, plan)` from `sersir/keys` on the decoded bytes.
It returns -1 on a miss.
Treat `plan` as opaque: the plugin tries a length projection, then a bounded
search for collision-free projections of the length and edge bytes. Hashing
only selects a single candidate; full equality is mandatory. Limit the search
to 512 spellings, 64 seeds per size and four slots per spelling. Fall back to
linear matching up to eight names and binary search beyond that. This avoids
per-schema code explosion and keeps work bounded even for long unknown keys.

## Collections and streaming

- `seq[T]` builds an owned collection. Fixed `array[N,T]` and tuples (including
  named tuples) use sequence framing and reject missing or extra elements.
  Reading these fixed products requires defaultable storage.
- `import sersir/maps` adds `Table[K,V]` for `Keyable` keys with codecs.
  String keys prefer named records (`nextField` receives width zero until
  `NoField`; paths use the actual key). Otherwise require native maps or
  return `unsupportedValue`. Never stringify keys. Reject a duplicate after
  decoding its key, before reading its value. Native paths use `/i/key` and
  `/i/value`, not key representations. Table order is not canonical.
- `import sersir/series` for `d.readSeries(T, state, consume)` and
  `s.writeSeries(count, state, produce)`. These process one sequence value,
  not an entire message. The caller owns `state`, the cursor and finalization.
  `consume(state: var C; item: sink T)` takes each decoded item synchronously;
  `produce(state: var C): T` runs exactly `count` times on success. A failure
  stops traversal and adds the item index. See [tests](../tests/tstandard.nim).

## Derivation and errors

The [typed plugin](../src/sersir/plugin/derivecodec.nim) supports two registration
paths. For a marker, a concept checks the requested direction against the
**resolved pragma symbol**. Its predicate returns a private nominal type.
The automatic body verifies the marker independently;
a client procedure of the same name is not a registration. For explicit registration,
the plugin emits overloads for the listed types. Both paths instantiate the
same [schema](../src/sersir/plugin/schema.nim) and [generator](../src/sersir/plugin/generate.nim)
for a concrete model, adapter and direction. There is no runtime registry.

Sem can resolve `Alias[int]` to `Payload[int]` or `ref Payload[int]`
before the typed plugin sees it. One syntax pass per explicit `derive*`
call preserves the family name alongside each specialization. Registration
checks the named declaration for misplaced `transparent`, but uses the
resolved type for the overload. Only an `object` or `ref object` owns a
layout. Aliases of the same type share one overload.

Both paths identify the specializing module by the compiler's `CodecSite[T]`
instance, not an import name. Internal requests carry the model as a tuple
typedesc `(T,)` so model routines cannot intercept registration.

The plugin requests semantic type declarations, including specialized
ancestors and enum selectors. Nimony 0.6.5 can drop a field pragma during
specialization. Match each active field by name and location in the generic
source, including `when`, `elif` and `else` arms. Recover only its pragmas;
keep the concrete symbol, type and visibility. Substitute concrete arguments
in expressions, never in labels.

To inspect the compiler input before changing this workaround, run the
[pragma probe](../tests/compiler/custom.nim) from the root with a fresh cache:

```sh
(
  cache=$(mktemp -d) || exit 1
  trap 'rm -rf "$cache"' EXIT
  "${NIMONY:-nimony}" --silentMake --nimcache:"$cache" check tests/compiler/custom.nim
)
```

On `e5cbbd77` the [inspection plugin](../tests/compiler/nifcheck.nim) prints
both field pragmas on `Box[T]` but only `first` on `Box[int]`. Both types
retain just the first type pragma. Group type options in one marker. Both
losses are fixed upstream in [Nimony #3606](https://github.com/nim-lang/nimony/pull/3606),
not on the pin.

[Binding](../src/sersir/plugin/binding.nim) keeps syntax as NIF. Per body, a
single uninstantiated template asks Nimony for qualified names, including
lone templates and overloads. Accept `module.f(arg)` only if the answer
still has the single probe argument. If a value shadows the self-module,
Nimony can return `f(value, arg)` instead. Retry without the qualifier and
filter by module identity. Never trust a filename alone.

Strip grouping parentheses only from callees. Qualify unambiguous calls
directly. For other heads, batch declaration requests in one `needTypes`
round per body. `T()`, `T(x)` and `T[U](x)` take the type itself. An `addr`
probe in the same dormant template identifies callable variables; call the
value outside any overload set. Only routine choices get a non-callable
first symbol to block lookup in the argument type's module.

Nimony ranks calls in the compiling module. For a foreign model competing
with `system` or `opt`, [ssPrefer](../src/sersir/plugin/probes.nim) checks each
group separately. A sole match needs no comparison, regardless of arity.
If both match, compare each with a no-conversion control. The controls
cover zero to three arguments and common library labels. Keep the labels
and infer one type per argument; explicit specializations use a separate
control. Prefer an exact model match, then an exact library match. Reject
unsupported shapes or two converting groups. Nimony checks the calls;
Sersir neither reads signatures nor runs the arguments.

Choose a **declaration**, not a value. A compile-time `when` emits one
`{.untyped.}` template per mixed call. A checked template can reopen lookup.
Diagnose at the declaration, outside the enclosing expression's `compiles`
probe. Keep the name defined on error to avoid secondary failures.
Bind ordinary and explicit arguments once, in dependency order. Reuse each
nested call by symbol and name intrinsic `typeof` results with local type
aliases. Only the chosen call expands at the use site. A present field
never runs its default.

This approximates the module tie-break, not arbitrary declaration scopes.
In particular, Nimony resolves defaults for omitted object fields at the
construction site. Use a model-local function to fix that site. See the
[model factory](../tests/callowner.nim) and [client overloads](../tests/tcallscope.nim).

Only generated syntax goes through the local symbol table. Each `let`,
`var` and `const` gets a fresh symbol. Bind the initializer before making
the symbol visible.
Branches restore shadowed symbols; `when` preserves declarations. Splice
user nodes without rewriting their identifiers. The same rules apply in
`compiles` checks and the executable body. See [capture tests](../tests/tcapture.nim).

Internal operations stay in library scope. The generated skeleton uses NIF
primitives for comparisons, short-circuit logic, increments and local array
access. Validate spelling indices against the name count (including aliases)
and positional indices against the field count.

Private names and bound symbols still admit overloads attached to an argument's
module. Pass only library values to validation, such as the boolean returned by
`nextElement`. When a call needs a model or adapter, select the specialized
[callee](../src/sersir/dispatch.nim) before supplying arguments, or emit an
anchored closed choice in generated code. Keep ordinary codecs, including
whole-collection codecs, and adapter operations open. See the [model](../tests/tmodeldispatch.nim)
and [adapter](../tests/tdispatch.nim) controls.

Fixed layouts have constant widths and indices. Conditional writers evaluate
predicates once.

### Structural annotations

`transparent` selects one actual field after specialization and inheritance.
The body forwards one value call, not a complete-message boundary or a
one-entry record. A successful read supplies the selected constructor
argument directly. Defaults for excluded fields run only after that call.

[Cycle detection](../src/sersir/plugin/forwarding.nim) follows the selected
field for one direction, keyed by concrete type symbol and reference depth.
Only refs before the first object count. A `ref` on a base denotes inheritance,
not another indirection at the root or at a flattened field.
A hook or a framed codec stops the walk. Only a potential cycle needs a
second check: inspect the signatures Nimony actually selects for the calls.
A custom overload breaks the chain. No runtime visited set or depth counter.

An `Opt` ends a write, but a present value need not advance the reader.
For a cycle through the standard option codec, the plugin inspects the
selected `readPresence` signature. Only Sersir's `{.framedPresence.}`
pragma permits recursion. The plugin compares symbols, not names. A
client overload of `consumesPresence` or a lookalike pragma has no effect.
Without that guarantee, the wrapper calls `readPresence` once: return
`none` on absence or raise `unsupportedValue` on presence. Ordinary
options and custom codecs keep their usual dispatch.

[Packed](../tests/packed.nim) marks its reader because both flags consume a byte:

```nim
import sersir, packed, std/[assertions, opt]

type
  Base = ref object of RootObj
  Chain {.serde(transparent).} = ref object of Base
    next: Opt[Chain]

var input = reader([1'u8, 0])
try:
  let chain = decode(input, Chain)
  case chain.next
  of Some(child): assert child.next.isNone
  of None(): panic "missing link"
except SerdeFailure as failure: panic diagnostic(failure).message
```

`flatten` is explicit structural access. The plugin batches `needTypes`
for the next set of annotated declarations, including their bases and generic
heads. It never follows ordinary field codecs. The schema keeps two views:

- An ordered list of **leaves** feeds the existing collision, dispatch,
  variant, presence and width logic. Container names never enter a key list.
- A **constructor tree** indexes those leaves. On write each access follows
  its own parent chain, including private field authority and base depth at
  each step. On read each active container contributes one nested constructor
  in the final expression. Even an empty record has a constructor, not a
  synthetic slot. The tree exists only inside the plugin.

This costs declaration requests and compile-time bookkeeping, but shares
record machinery with a handwritten flat model. No second reader, replay,
runtime field list, parent catch-all map or adapter change is needed. The
outer record alone knows whether a key is unknown. A nullable or variant
container would need a separate presence or selection rule, so it is not
inferred from a subset of its fields. See the [layout contract](annotations.md#transparent-wrappers-and-flat-records).

### Single-pass sums

The [layout matrix](models.md#choose-a-named-sum-layout) depends on
when the reader can identify a value's codec. Two native constructors may
use the same payload key with different types or hooks. A leading tag
selects one constructor before either codec runs. An internal tag consumes
index zero of the payload record. An adjacent tag opens a two-field
envelope and keeps the payload record intact. Accepting a late tag for
arbitrary payloads would require saving input or trying multiple codecs.

Untagged constructors share the explicit case reader's typed slots, alias
checks and branch evidence. Each spelling identifies one field statically.
The plugin binds an inferred branch to its constructor symbol and builds
that constructor once. It rejects ambiguous schemas at instantiation.
Positional adapters have no keys to inspect and retain the default ordinal
layout. These choices need no new adapter operations.

### Generated readers

Readers stage fields in `FieldSlot[T]`. Missing is distinct from present
`none`; neither staging nor extraction needs `default(T)`. Initialize grouped
slots directly to the inactive branch, not through an open array-element
default. Constructors select variants without switching a live discriminator.
See [models](models.md) and [annotations](annotations.md).

The [generator](../src/sersir/plugin/generate.nim) reduces the work **after**
expansion at the cost of a larger host plugin. These thresholds are heuristics,
not model limits:

- [Wide records](../tests/twide.nim) without selectors (16+ fields): finish
  defaults, check presence in declaration order, then move values through
  [non-raising slot operations](../src/sersir/layout.nim). Groups of eight or
  more identical built-in numeric or boolean fields share a read and duplicate
  check. Managed values and custom readers keep individual slots.
- [Independent cases](../tests/tchoices.nim) (at least two selectors and eight
  combinations): select tags once and share inactive-field checks, defaults
  and presence checks across constructors. Move managed values only in the
  selected branch. The constructor count is still a product. Passing runtime
  tags alone would reproduce that product in Nimony and invoke defaults even
  for supplied payloads.

Nested cases use recursive selection. Ignored payloads and fields inherited
through multiple levels keep the direct path to preserve default and error
order. Compare [first use and cached edits](../bench/compile/README.md#cache-protocol)
separately from clean builds.

### Errors

`reject(kind, message)` raises `SerdeFailure` inside a traversal. `atPath`
prepends an RFC 6901 segment only on failure (`~` → `~0`, `/` → `~1`). The
message boundary detaches `kind`, `path` and `message`. Root path: `""`.
Use a nonempty message. Distinguish invalid framing (`invalidSyntax`), a
valid value of a different type (`wrongType`), numeric overflow (`outOfRange`)
and unused input after a complete value (`trailingData`). Unsupported adapter
capabilities use `unsupportedValue`, not a silent conversion. Preserve nested
paths. Report only the first error; an adapter need not scan past it. On
truncation the path can depend on whether a length prefix exposes the error.
Do not replace an invalid present value with a default. Test against fixed
wire fixtures, not just inverses: [Packed](../tests/tprotocol.nim) rejects 128
for `int8` at `/0/scores/1`; [named records](../tests/tnamed.nim) check alias
collisions, skipped values and unknown keys.
