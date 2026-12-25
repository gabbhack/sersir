# Sersir Protocol 3

A model overload reads or writes **one value**. An adapter owns syntax, cursor,
framing, limits and storage. Generic calls resolve statically in Nimony. No
visitor hierarchy, format switch, global registry or compulsory allocation.

## Compatibility boundary

See the [1.0 guide](release.md) for supported imports, ownership
exceptions and wire compatibility.

`SersirProtocolVersion` is the integer **3**. It versions the source contract,
not the compiler, binary ABI, a package release or an encoded payload. Nothing
inserts this number into messages. [Check the version](../src/sersir/protocol.nim)
at adapter import, not just in tests. A type-only import can bring competing
operations into lookup. Keep `serialize`, `deserialize`, and adapter events
(including finalizers) open. Prefer direct checked calls at a message boundary;
finalize exactly once after success. For a callback parameter, `(block: fn)(x)`
keeps lookup on the value rather than reopening the name as a call.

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

## Paired schema boundary (S19)

This section fixes the normative 1.0 boundary between paired schemas,
directional schemas, optional values (D1) and manual overloads. Closing S19
defines this specification only; enforcement and runtime tests are owned by
S09 and S20 (see the ownership map below).

### Owner declarations

| Owner declaration | Contract |
|---|---|
| `{.serde(...).}` | Single paired structural schema. Keys, positions, selectors, exclusions, representation type (`via(W)` / `with(C)`), and the single `transparent` participant must agree across both directions. |
| `{.serialize(...).}` | Write only. Directional names and skips (`renameSerialize`, `skipSerializing`, `skipPrivateSerializing`, `skipSerializeIf`) are permitted. No reader is required. |
| `{.deserialize(...).}` | Read only. Incomplete projections and read-only options (`renameDeserialize`, `skipDeserializing`, `skipPrivateDeserializing`) are permitted. No writer is required. |

- A paired `{.serde(...).}` declaration forbids `renameSerialize`,
  `renameDeserialize`, `skipSerializing`, `skipDeserializing`,
  `skipPrivateSerializing`, `skipPrivateDeserializing`, and `skipSerializeIf`.
- An independent directional declaration (`{.serialize(...).}` or
  `{.deserialize(...).}`) allows only options applicable to that direction.
- `skipSerializeIf(predicate)` calls `predicate(value): bool` once on write; it
  is not a restoration rule on read.
- Two independent contracts for one business value must be expressed as
  separate types or explicit codecs, never as two markers on one declaration.

### Proof boundary: local PAIR vs manual overloads

1. **Library-described directions (local PAIR).** During schema normalization,
   Sersir validates both directions of a paired schema jointly, not merely
   uniqueness within each direction separately. Every emitted output key must
   resolve back to the same `FieldId`, field participation/activity must match,
   and every allowed absence must have an explicit restoration policy. This
   check operates on declarations and does **not** instantiate the opposite
   procedure's body.
2. **Nested types.** Across structural fields, `flatten`, and standard
   containers (`seq`, `Opt`, etc.), Sersir respects the available declaration
   of the nested type. An explicitly one-way child (such as `{.deserialize.}`)
   does not become a pair merely because another overload exists elsewhere. Use
   a directional parent for a projection, or an explicit representation
   (`with(C)` / `via(W)`) for a pair. Sersir never synthesizes a pair witness
   from two unrelated declarations.
3. **Manual overloads are not globally certified.** Ordinary manual `serialize`
   and `deserialize` calls check only the selected signature and effect set
   (`raises: SerdeFailure` or narrower). Sersir provides **no global proof**
   that imported manual write and read overloads are semantic inverses. For
   example, if a manual writer encodes a record as a scalar while an
   incompatible reader expects a record, decoding fails at runtime with
   `wrongType` rather than at compile time (counterexample A52). Authors of
   manual codecs document and test both directions independently.
4. **Non-guarantees.** A paired schema does not promise restoration of an
   excluded `skipped` cache from wire bytes, preservation of unknown keys in a
   projection, or success of arbitrary validators. When a client compiles only
   a writer or only a reader, the unused direction is checked on the shared
   declaration without instantiating its body.

### D1: `Opt[T]` describes the value, not key optionality

Under owner decision **D1**, `Opt[T]` describes a nullable value (`none` ↔
`null`/`nil`, `some(v)` ↔ value). An ordinary named field of type `Opt[T]`
still requires its key on the wire:

| Policy | Key absent | Key present / write |
|---|---|---|
| `Required` (default, including ordinary `Opt[T]`) | `missingField` | Read and write normally: explicit `null`/`nil` reads `none`, writing `none` keeps the key with `null`/`nil`. |
| `UseDefault` (`defaultValue` / `defaultWith`) | Apply default or call factory once | Never replaces malformed input or explicit `null`; writing `none` keeps the key. |
| `RestoreNone` (`omitNone`) | Restore outer `none` | Omit key on write when outer value is `none`; pass `some(v)` through the full outer `Opt` codec. |
| `Excluded` (`skipped`) | Explicit restoration or valid default | Not written; incoming key is validated, skipped within limits, and counted for duplicates. |

- `omitNone` is restricted to ordinary named `Opt` fields: not selectors, not
  `transparent` participants, not positional layouts, and not combined with an
  explicit default.
- For nested `Opt[Opt[T]]`, `some(none)` yields `unsupportedValue` in JSON and
  MessagePack rather than silently collapsing to `null`, while Postcard encodes
  distinct presence flags (`01 00`).

### Acceptance check ownership

S19 establishes the normative boundary specification; implementation and
verification of the corresponding acceptance checks belong to downstream cards:

| Acceptance checks | Owner card | Scope |
|---|---|---|
| A01, A02, A03, A04, A51, A52, A53 | S09 | Validated schema plan, local PAIR enforcement, directional checks without opposite-body instantiation, one-way child rejection, manual overload non-certification (A52), `with(C)` / `via(W)` declaration agreement. |
| A43, A44 | S20 | `MissingPolicy` and D1 `Opt[T]` value-vs-key rules (explicit `null`/`nil` ↔ `none`, present value `some(25)`, keeping key on write). |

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

Write counts and record widths are `int`. Indices start at zero. Use
`ElementPosition(i)` for sequences, `RecordPosition(i)` for fields (including
static fields) and `PairPosition(i)` for both sides of a map entry. Do not
convert between domains. `openSeq` and `openMap` return `ContainerSize`:
`ExactCount(length: n)` for a length prefix or `UnknownCount()` for a stream.
Pass that size to `nextElement` or `nextKey` unchanged. The required `nextElement` and
`nextField` operations consume framing, **never** the child.
Return `false` or `NoField()` at end, including for empty containers. The
caller probes once past the last child, then calls `close*` to validate the
terminator. Never return a negative exact count. `exactSize(size)` rejects both
negative and unknown sizes for readers requiring an exact count.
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
| Start | `beginMap(pairCount)` | `n = openMap()` (exact or unknown pair count) |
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

- `KnownEnd()` ends the record.
- `KnownHit(spelling: SpellingId(i))` indexes the sorted accepted names.
  The generator checks bounds, maps aliases to one slot and preserves the
  actual spelling for diagnostics. A skipped spelling bypasses `onUnknownKeys`.
- `KnownUnknown(name: key)` carries an owned unknown name for diagnostics and hooks.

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
canSkip): PlanMatch` instead of `nextKnownField`. The arguments after
`index` are the sorted `openArray[string]`, a `SpellingHint`,
an opaque `openArray[int]` plan and a `bool`. The reader
must consume the same framing and charge the same budgets as `nextField`.
Return one of:

- `PlanHit(spelling: id)`. The generator checks the `SpellingId` before indexing.
- `PlanEnd()` at the terminator, or `PlanUnknown(name: key)` with an owned
  name and the value still unread.
- Only if `canSkip`, `PlanSkipped()` after consuming an **unknown** key and
  its complete value. Prepend the actual key if skipping the value fails.
  The generator counts the item once. Strict schemas, unknown-key hooks and
  internal tags never allow this shortcut. Known ignored fields must still
  reach duplicate detection.

If `expected.found`, `expected.id` is a spelling index for a
possible next key consisting of ASCII letters, digits, dot, dash or underscore.
Use it only after an exact wire comparison. A miss must work at the same
cursor position. After any hit, even on an alias or after a skipped key,
the hint resumes at the next slot in declaration order. Use
`plannedIndex(key, names, plan)` from `sersir/keys` on the decoded bytes.
It returns a `SpellingHint` with `found == false` on a miss.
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
instance, not an import name. Internal requests use structural tuples for
both type witnesses `(T,)`, `(A,)` and the operands `(adapter, value)`.
Neither the model nor the adapter can attach an overload to intercept the
body plugin. The plugin extracts the original symbols without constructing
a runtime tuple, so reads advance the same cursor and initialize `result`
directly.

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
round per body. An `addr` probe in the same dormant template identifies
callable variables; call the value outside any overload set. Only routine
choices get a non-callable first symbol to block lookup in the argument
type's module.

Prefer the model namespace by name, not an overload competition between
groups. Otherwise resolve among the library candidates. A bare implicit
default (`defaultValue`) is bound to `system.default(T)`. Explicit
`defaultValue` accepts only a literal, named constant, or simple enum member
(including holey enums and enum aliases). Computed defaults use
`defaultWith(make)` or `defaultWith(m.make[T])`, calling a named zero-argument
owner factory once only on the missing-field branch (and rejecting type
constructors, calls with arguments, operators, and lambdas). Invalid bindings
are diagnosed with source location and a hint to extract a function.

The body plugin receives the actual adapter, value/result and a type witness.
It can defer expansion while either type is unresolved. The generated body
is then checked against the selected adapter; ordinary generic procs do not
need to disable checking. Registration still takes syntax to retain aliases.

In particular, Nimony resolves defaults for omitted object fields at the
construction site. Use a model-local function to fix that site. See the
[model factory](../tests/callowner.nim) and [client overloads](../tests/tcallscope.nim).

Only generated syntax goes through the local symbol table. Each `let`,
`var` and `const` gets a fresh symbol. Bind the initializer before making
the symbol visible.
Branches restore shadowed symbols; `when` preserves declarations. Splice
user nodes without rewriting their identifiers. See [capture tests](../tests/tcapture.nim).

Internal operations stay in library scope. The generated skeleton uses NIF
primitives for comparisons, short-circuit logic, increments and local array
access. Validate spelling indices against the name count (including aliases)
and positional indices against the field count.

Private names and bound symbols still admit overloads attached to an argument's
module. Pass only library values to validation, such as the boolean returned by
`nextElement`. In generated code use an anchored closed choice for internal
operations. Keep ordinary codecs, including
whole-collection codecs, and adapter operations open. See the [model](../tests/tmodeldispatch.nim)
and [adapter](../tests/tdispatch.nim) controls.

Fixed layouts have constant widths and indices. Conditional writers evaluate
predicates once.

### Operation classification and binding isolation (S10)

Every symbol emitted by the plugin or library generic code belongs to one of
four explicit classes:

| Class | Operations | Resolution & isolation mechanism |
|---|---|---|
| **Open** (Nimony ADL/overloads) | `serialize(s, v)`, `deserialize(d, T)`, manual whole-collection codecs (`seq[T]`, `Opt[T]`, `Table[K, V]`, `array[N, T]`), adapter protocol hooks (`beginRecord`, `writeField`, `writeStaticField`, `nextField`, `nextKnownField`, `nextPlannedField`, `readPresence`, `skipValue` via `ignoreValue`, etc.) | Unbound identifiers in `generate.nim` skeleton and checked generic concepts in `codecs.nim` / `maps.nim`. No separate pair witness is required on a manual codec. |
| **Closed** (Sersir bookkeeping) | `emptySlot`, `filled`, `present`, `supplied`, `takeField`, `takeReady`, `emptyOption`, `isSomeOption`, `peekTag`, `requireFields`, `requireWidth`, `requireNamed`, `ignoreValue`, `closeVariant`, `readVariant`, `finishVariant`, `readTag`, `readContent`, `finishContent`, `convertValue`, `selfConversion`, `absentOnly`, `ssHasMarker`, `reject`, `spellingHint`, `position`, `checkedSpelling`, `ssCheckConst`, `ssCheckBinding`, `ssBindExpr`, `ssRegister`, `optSome` (`std/opt.some`), `tableLookup` (`std/tables.contains`), `tableStore` (`std/tables.[]=`), `seqAppender` (`system.add`), `sequenceWriter`, `system.default(T)` for implicit defaults, and NIF primitives (`IncS`, `EqX`, `LtX`, `LeX`, `NotX`, `AndX`, `OrX`, `ArratX`) | Anchored closed choices (`CchoiceX` + non-callable compiler-namespace anchor via `anchors.nim`), `plugin/stdops.nim`, local proc pointers in `codecs.nim`, and direct NIF primitives in `generate.nim`. |
| **Declaration-site** (owner-bound user refs) | `defaultValue` (named constants & simple enum members), `defaultWith(make)` / `defaultWith(m.make[T])`, `validate`, `skipSerializeIf`, `serializeWith`, `deserializeWith`, `deserWith` witness + operations, `onUnknownKeys`, `fromWire`/`tryFrom`/`into`/`tryInto` | `plugin/binding.nim`: `from "<owner-file>" as ssModule<owner> import nil`, dormant lookup template filtered by semantic `moduleId == owner`, anchored `CchoiceX` on calls, and compile-time checks (`ssCheckBinding`, `ssCheckConst`). |
| **Local** (hygienic NIF locals) | All generated variables/constants (`ssObj`, `ssWriter`, `ssReader`, `result`, `ssIndex`, `ssCount`, `ssSlot`, `ssPath`, `ssNames`, `ssSlots`, `ssOrder`, `ssExpected`, `ssLookup`, `ssKey`, `ssName`, `ssPosition`, `ssNumber`, `ssOrdinal`, `ssPositions`, `ssValue*`, `ssIgnored*`, `ssSpelling*`, `ssGroup*`, `ssOffset`, `ssGate*`, `ssActive*`, `ssBranch*`, `ssTag*`, `ssScalar*`, `ssWrite*`, `ssInner`, `ssRequired`, `ssNif*`) | Fresh `genSym()` per declaration in `generate.nim:splice`, scoped to the skeleton only; user nodes are spliced verbatim without entering `c.locals`. |

### Compiler workarounds (Nimony 0.6.5 / `e5cbbd77`)

Every workaround kept for the pinned compiler records its cause, minimal
reproducer, compiler version, and removal condition:

| Workaround | Cause on `e5cbbd77` | Minimal repro | Removal condition |
|---|---|---|---|
| Anchored `CchoiceX` (`anchors.nim`, `generate.nim`, `binding.nim`) & `plugin/stdops.nim` (`optSome`, `tableLookup`, `tableStore`) | Even a closed choice (`CchoiceX`) or qualified call (`opt.some`, `tables.[]=`) pulls type-bound client overloads (ADL) via its first symbol's basename — e.g. client `some` turns `some(7)` into `none` on C and native. | `tests/tmodeldispatch.nim`, `tests/ts10binding.nim` | Nimony revision where closed choices and qualified stdlib calls do not admit client ADL overloads on C and native debug/release. |
| Direct NIF primitives (`IncS`, `EqX`, `LtX`, `LeX`, `NotX`, `AndX`, `OrX`, `ArratX`) in `generate.nim` | Unprotected `inc` or operator calls can pick up client shadows (e.g. client `proc inc*(x: var int)` corrupts field indices and drops Postcard fields). | `tests/toperations.nim`, `tests/ts10binding.nim` | Nimony revision guaranteeing closed stdlib operator binding without ADL (or keep permanently as zero-overhead NIF primitives). |
| Local proc pointers (`seqAppender`, `sequenceWriter`) & `(block: fn)(x)` in `codecs.nim` / `series.nim` | Direct `add(result, elem)` or `consume(state, item)` in checked generics still admits client ADL overloads attached to `T` or `C`. | `tests/tmodeldispatch.nim` (`add`, `consume`), `tests/ts10binding.nim` | Nimony revision where `system.add` and callback parameter calls ignore client type-bound overloads. |
| Structural tuple witnesses `(T,)`, `(A,)` & `deferExpansion()` (`derive.nim`, `derivecodec.nim`, `stdops.nim`, `enumcodec.nim`) | Passing `T`/`A` directly lets model/adapter modules attach competing plugin overloads; expanding before `A` is concrete reopens resolved calls. | `tests/tmodeldispatch.nim` (`template ssWriteBody*(...; x: Invoice; ...)`) | Nimony revision where plugin template invocations bind strictly to their declared symbol without argument ADL and keep deferred specializations. |
| Single grouped type marker & generic field pragma recovery (`schema.nim:fieldPragmas`) | Nimony `0.6.5` (`e5cbbd77`) drops custom type pragmas after the first on types/aliases and coalesces custom field pragmas after the first on specialized generic fields (fixed upstream in Nimony #3606). | `tests/compiler/custom.nim` (`nifcheck.nim`) | Upgrading compiler pin past Nimony #3606 and verifying multiple type and specialized field pragmas survive in `.s.nif` on clean and shared caches. |
| Dormant lookup template + self-module fallback + `addr` probe (`binding.nim`) | Typed plugin params cannot receive lone templates/magics; `needTypes` returns only `TypeY`/`TypevarY`/`StaticTypevarY` (not routines/consts/vars); a value named after the file turns `m.f(arg)` into `f(m, arg)`. | `tests/shadow.nim` + `tests/tlookup.nim`, `tests/thandlers.nim` | Nimony plugin API exposing declaration-site symbol lookup and symbol kinds directly. |
| Explicit `emptySlot` array init & `swap` in `takeReady` (`layout.nim`), owner factory for nested defaults | Nimony resolves omitted object fields and `default(array[N, T])` at the instantiation/construction site, so `Inner()` or `move(slot)` can call a client `default`. | `tests/callowner.nim` + `tests/tcallscope.nim` | Nimony revision binding omitted-field `default` in the declaring module of the constructed type. |
| Move-only `FieldSlot[T]` (`=copy` `{.error.}`) & `optSome` without fixed proc type (`layout.nim`, `stdops.nim`) | `std/opt.some` parameter mode varies across Nimony revisions (`T` vs `sink T`); ordinary `Opt` extraction can copy managed payloads instead of moving. | `tests/tseqsink.nim`, `tests/guards/check.sh`, `tests/ts10binding.nim` | Single pinned `std/opt.some` sink contract across supported Nimony revisions (`FieldSlot[T]` remains part of zero-copy staging). |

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
