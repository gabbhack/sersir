# How Sersir generates codecs

## Replaceable parts

| Module | Responsibility | Replace without changing |
|---|---|---|
| [errors](../src/sersir/errors.nim) | Failure channel, owned diagnostics, paths | Wire layout |
| [protocol](../src/sersir/protocol.nim) | Structural concepts, field events | Model declarations |
| [numbers](../src/sersir/numbers.nim), [codecs](../src/sersir/codecs.nim) | Scalars, options, collections, scoped reads | Framing and I/O |
| [core](../src/sersir/core.nim) | One message → value or `SerdeFailure` | Nested codecs |
| [borrow](../src/sersir/borrow.nim), [binary](../src/sersir/binary.nim) | One input borrow, checked spans and byte-backed text | Owned decoding |
| [derive](../src/sersir/derive.nim) | Grouped owner markers (`serde`, `serialize`, `deserialize`) | Schema and code generation |
| [layout](../src/sersir/layout.nim) | Generated slots, variant and capability helpers | Schema analysis |
| [keys](../src/sersir/keys.nim), [series](../src/sersir/series.nim), [maps](../src/sersir/maps.nim) | Optional extensions | Baseline adapter contract |

`protocol` imports only `errors`. `core` adds codecs and message boundaries.
`sersir` exposes the model API, `core` and `borrow`. The NIF plugin runs
at compile time. Neither the core nor generated code imports an adapter.
A format package imports Sersir, not another format. Keep file handles,
stream buffers, text policies and concrete entry points in that package.

See the [public imports](../docs/release.md#choose-a-boundary) for the supported API.
`derive` exports two predicates for generic concept lookup, excluded from the
facade. Generated skeletons bind implementation symbols at definition time;
ordinary value codecs and adapter operations use open overload resolution.
An explicit `with(C)` resolves codec type `C` in the owner scope and dispatches
`serialize(s, x, C)` / `deserialize(d, T, C)` via open overload resolution. See
[hooks and explicit codecs](../docs/annotations.md#hooks-and-explicit-codecs).

## Derivation

The [typed plugin](../src/sersir/plugin/derivecodec.nim) uses a single grouped
owner-marker entry point (`{.serde(...).}`, `{.serialize(...).}`, or
`{.deserialize(...).}`) on the declaring `object` or `ref object`. A concept
checks the requested direction against the **resolved pragma symbol**, returning
a private nominal type; the automatic body verifies the marker independently so
a client procedure of the same name cannot register a model. Every concrete
`(model, adapter, direction)` specialization passes through
[schema](../src/sersir/plugin/schema.nim),
[plan](../src/sersir/plugin/plan.nim) (validating local PAIR consistency,
key tables, missing policies and the non-Cartesian constructor graph) and
[generator](../src/sersir/plugin/generate.nim). There is no runtime registry.

Only the declaring `object` or `ref object` owns a layout; aliases to a marked
type share its generated codec without registering separate policies.

The plugin identifies the specializing module via the compiler's `CodecSite[T]`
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

### Operation classification and binding isolation

Every symbol emitted by the plugin or library generic code belongs to one of
four explicit classes:

| Class | Operations | Resolution & isolation mechanism |
|---|---|---|
| **Open** (Nimony ADL/overloads) | `serialize(s, v)`, `deserialize(d, T)`, manual whole-collection codecs (`seq[T]`, `Opt[T]`, `Table[K, V]`, `array[N, T]`), adapter protocol hooks (`beginRecord`, `writeField`, `writeStaticField`, `nextField`, `nextMatchedField`, `peekKind`, `readPresence`, `skipValue` via `ignoreValue`, etc.) | Unbound identifiers in `generate.nim` skeleton and checked generic concepts in `codecs.nim` / `maps.nim`. No separate pair witness is required on a manual codec. |
| **Closed** (Sersir bookkeeping) | `emptySlot`, `filled`, `present`, `supplied`, `takeField`, `takeReady`, `emptyOption`, `isSomeOption`, `peekTag`, `requireFields`, `requireWidth`, `requireNamedWriter`, `requireNamedReader`, `requireNonNil`, `checkWriteMode`, `checkReadMode`, `selectBranch`, `fallbackBranch`, `ignoreValue`, `closeVariant`, `readVariant`, `finishVariant`, `readTag`, `readContent`, `finishContent`, `selfConversion`, `absentOnly`, `ssHasMarker`, `reject`, `spellingHint`, `position`, `checkedSpelling`, `ssCheckConst`, `ssCheckBinding`, `ssBindExpr`, `ssCheckViaCycle`, `optSome` (`std/opt.some`), `tableLookup` (`std/tables.contains`), `tableStore` (`std/tables.[]=`), `seqAppender` (`system.add`), `sequenceWriter`, `system.default(T)` for implicit defaults, and NIF primitives (`IncS`, `EqX`, `LtX`, `LeX`, `NotX`, `AndX`, `OrX`, `ArratX`) | Anchored closed choices (`CchoiceX` + non-callable compiler-namespace anchor via `anchors.nim`), `plugin/stdops.nim`, local proc pointers in `codecs.nim`, and direct NIF primitives in `generate.nim`. |
| **Declaration-site** (owner-bound user refs) | `defaultValue` (named constants & simple enum members), `defaultWith(make)` / `defaultWith(m.make[T])`, `validate`, `skipSerializeIf`, `with(C)` type ref, `via(W)` wire type ref, `onUnknownKeys` | `plugin/binding.nim`: `from "<owner-file>" as ssModule<owner> import nil`, dormant lookup template filtered by semantic `moduleId == owner`, anchored `CchoiceX` on calls, and compile-time checks (`ssCheckBinding`, `ssCheckConst`, `ssCheckViaCycle`). |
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
inferred from a subset of its fields. See the [layout contract](../docs/annotations.md#transparent-wrappers-and-flat-records).

### Single-pass sums

The [layout matrix](../docs/models.md#choose-a-named-sum-layout) depends on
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
See [models](../docs/models.md) and [annotations](../docs/annotations.md).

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
