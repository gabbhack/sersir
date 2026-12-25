## MissingPolicy, D1 Opt[T], omitNone, effect/tag ordering, and positional width
## invariants (S20: A18-A22, A43-A46, A59-A62, A106).
{.feature: "assumeSync".}
import checkcalls
import std/[assertions, opt, strutils]
import sersir
import sersir/plugin/markers
import named
from packed import PackedWriter, PackedReader, reader

# ---------------------------------------------------------------------------
# Named presence-aware adapter (models JSON/MessagePack null/nil semantics:
#   - writePresence(true) sets pendingSome; writePresence(false) while pendingSome
#     rejects with unsupportedValue (some(none) ambiguity, A62), else writes null.
#   - readPresence() peeks null token (consumes null -> false, else leaves value -> true).
#   - readInt() on null token rejects with wrongType (A22).
# ---------------------------------------------------------------------------
type
  ValKind = enum
    vkNull, vkBool, vkInt, vkStr
  Val = object
    case kind: ValKind
    of vkNull: discard
    of vkBool: b: bool
    of vkInt: i: int64
    of vkStr: s: string

  NullWriter = object
    keys: seq[string]
    vals: seq[Val]
    pendingSome: bool

  NullReader = object
    keys: seq[string]
    vals: seq[Val]
    kpos: int
    vpos: int

template namedFields*(w: NullWriter): bool = true
proc writeBool*(w: var NullWriter; v: bool) =
  w.pendingSome = false
  w.vals.add Val(kind: vkBool, b: v)
proc writeInt*(w: var NullWriter; v: int64) =
  w.pendingSome = false
  w.vals.add Val(kind: vkInt, i: v)
proc writeString*(w: var NullWriter; v: string) =
  w.pendingSome = false
  w.vals.add Val(kind: vkStr, s: v)
proc writePresence*(w: var NullWriter; present: bool) {.raises: SerdeFailure.} =
  if present: w.pendingSome = true
  elif w.pendingSome:
    w.pendingSome = false
    reject(unsupportedValue, "some(none) is ambiguous")
  else:
    w.vals.add Val(kind: vkNull)
proc beginSeq*(w: var NullWriter; count: int) = w.pendingSome = false
proc writeElement*(w: var NullWriter; index: ElementPosition) = discard
proc endSeq*(w: var NullWriter) = discard
proc beginRecord*(w: var NullWriter; count: int) = w.pendingSome = false
proc writeField*(w: var NullWriter; index: RecordPosition; name: string) = w.keys.add name
proc endRecord*(w: var NullWriter) = discard
proc finishWrite*(w: var NullWriter): seq[string] = w.keys

template namedFields*(r: NullReader): bool = true
proc readBool*(r: var NullReader): bool {.raises: SerdeFailure.} =
  if r.vpos >= r.vals.len or r.vals[r.vpos].kind != vkBool: reject(wrongType, "expected bool")
  result = r.vals[r.vpos].b
  inc r.vpos
proc readInt*(r: var NullReader): int64 {.raises: SerdeFailure.} =
  if r.vpos >= r.vals.len or r.vals[r.vpos].kind != vkInt: reject(wrongType, "expected int")
  result = r.vals[r.vpos].i
  inc r.vpos
proc readString*(r: var NullReader): string {.raises: SerdeFailure.} =
  if r.vpos >= r.vals.len or r.vals[r.vpos].kind != vkStr: reject(wrongType, "expected string")
  result = r.vals[r.vpos].s
  inc r.vpos
proc readPresence*(r: var NullReader): bool {.raises: SerdeFailure.} =
  if r.vpos >= r.vals.len: reject(invalidSyntax, "unexpected end")
  if r.vals[r.vpos].kind == vkNull:
    inc r.vpos
    return false
  result = true
proc openSeq*(r: var NullReader): ContainerSize = ExactCount(length: 0)
proc nextElement*(r: var NullReader; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq*(r: var NullReader) = discard
proc openRecord*(r: var NullReader) = discard
proc nextField*(r: var NullReader; index: RecordPosition; count: int): FieldKey =
  if r.kpos >= r.keys.len: return NoField()
  result = ByName(name: r.keys[r.kpos])
  inc r.kpos
proc closeRecord*(r: var NullReader) = discard
proc skipValue*(r: var NullReader) =
  if r.vpos < r.vals.len: inc r.vpos
proc finishRead*(r: var NullReader) = discard

template decodeNullWith(d, T, hints: untyped): untyped {.untyped.} =
  block:
    proc run(r: var NullReader): T {.raises: SerdeFailure.} =
      ssReadBodyWith((T, ), "", hints, CodecSite[T], (r, result), (NullReader, ))
      r.finishRead()
    run(d)

func vNull(): Val = Val(kind: vkNull)
func vBool(b: bool): Val = Val(kind: vkBool, b: b)
func vInt(i: int64): Val = Val(kind: vkInt, i: i)
func vStr(s: string): Val = Val(kind: vkStr, s: s)

# ---------------------------------------------------------------------------
# A18: skipped L + ordinary R factories execute LR, once each, stop on first error
# across both small and 16-field wide models and all forced strategies.
# ---------------------------------------------------------------------------
var trace = ""
var failL = false

proc makeL(): int {.raises: SerdeFailure.} =
  trace.add "L"
  if failL: reject(invalidValue, "L failed")
  result = 11

proc makeR(): int {.raises: SerdeFailure.} =
  trace.add "R"
  result = 22

type
  SmallLR {.serde.} = object
    left {.skipped, defaultWith(makeL).}: int
    right {.defaultWith(makeR).}: int

  WideLR {.serde.} = object
    f0 {.skipped, defaultWith(makeL).}: int
    f1 {.defaultWith(makeR).}: int
    f2 {.defaultValue: 0.}: int
    f3 {.defaultValue: 0.}: int
    f4 {.defaultValue: 0.}: int
    f5 {.defaultValue: 0.}: int
    f6 {.defaultValue: 0.}: int
    f7 {.defaultValue: 0.}: int
    f8 {.defaultValue: 0.}: int
    f9 {.defaultValue: 0.}: int
    f10 {.defaultValue: 0.}: int
    f11 {.defaultValue: 0.}: int
    f12 {.defaultValue: 0.}: int
    f13 {.defaultValue: 0.}: int
    f14 {.defaultValue: 0.}: int
    f15 {.defaultValue: 0.}: int

assert "construct=direct" in ssPlanDump((SmallLR, ))
assert "construct=batch" in ssPlanDump((WideLR, ), "batch")

template checkLR(T: untyped; hints: untyped) {.untyped.} =
  block:
    failL = false
    trace = ""
    var d1 = NullReader()
    let v1 = must(decodeNullWith(d1, T, hints))
    assert trace == "LR"
    when T is SmallLR:
      assert v1.left == 11 and v1.right == 22
    else:
      assert v1.f0 == 11 and v1.f1 == 22

    failL = true
    trace = ""
    var d2 = NullReader()
    let e2 = rejected(decodeNullWith(d2, T, hints))
    assert e2.kind == invalidValue and trace == "L"
    failL = false

proc testA18() =
  checkLR(SmallLR, "linear,direct")
  checkLR(SmallLR, "switch,direct")
  checkLR(SmallLR, "switch,batch,ungrouped")
  checkLR(SmallLR, "switch,batch,grouped")
  checkLR(WideLR, "linear,direct")
  checkLR(WideLR, "switch,batch,ungrouped")
  checkLR(WideLR, "switch,batch,grouped")

# ---------------------------------------------------------------------------
# A19: inactive skipped field with alias oldMemo -> invalidValue /oldMemo;
# active branch with both spellings -> duplicateField.
# ---------------------------------------------------------------------------
type
  SingleBranch {.serde.} = object
    case active: bool
    of true:
      memo {.skipped, aliases("oldMemo"), defaultValue: 5.}: int
      val: int
    of false:
      other: int

  ThreeBranches {.serde.} = object
    case a: bool
    of true:
      memo {.skipped, aliases("oldMemo"), defaultValue: 5.}: int
      va: int
    of false: discard
    case b: bool
    of true: vb: int
    of false: discard
    case c: bool
    of true: vc: int
    of false: discard

assert "construct=direct" in ssPlanDump((SingleBranch, ))
assert "construct=shared" in ssPlanDump((ThreeBranches, ))

proc testA19() =
  # DirectConstruct: inactive skipped alias -> invalidValue /oldMemo
  var d1 = NullReader(keys: @["active", "other", "oldMemo"], vals: @[vBool(false), vInt(1), vInt(9)])
  let e1 = rejected(decode(d1, SingleBranch))
  assert e1.kind == invalidValue and e1.path == "/oldMemo"

  # DirectConstruct: active skipped duplicate -> duplicateField /oldMemo
  var d2 = NullReader(keys: @["active", "memo", "oldMemo", "val"], vals: @[vBool(true), vInt(1), vInt(2), vInt(3)])
  let e2 = rejected(decode(d2, SingleBranch))
  assert e2.kind == duplicateField and e2.path == "/oldMemo"

  # SharedChoiceConstruct: inactive skipped alias -> invalidValue /oldMemo
  var d3 = NullReader(keys: @["a", "b", "c", "oldMemo"], vals: @[vBool(false), vBool(false), vBool(false), vInt(9)])
  let e3 = rejected(decode(d3, ThreeBranches))
  assert e3.kind == invalidValue and e3.path == "/oldMemo"

  # SharedChoiceConstruct: active skipped duplicate -> duplicateField /oldMemo
  var d4 = NullReader(keys: @["a", "b", "c", "memo", "oldMemo", "va"],
                      vals: @[vBool(true), vBool(false), vBool(false), vInt(1), vInt(2), vInt(3)])
  let e4 = rejected(decode(d4, ThreeBranches))
  assert e4.kind == duplicateField and e4.path == "/oldMemo"

  # SharedChoiceConstruct: active skipped succeeds when absent
  var d5 = NullReader(keys: @["a", "b", "c", "va"], vals: @[vBool(true), vBool(false), vBool(false), vInt(4)])
  let r5 = must(decode(d5, ThreeBranches))
  assert r5.a and r5.memo == 5 and r5.va == 4

# ---------------------------------------------------------------------------
# A20, A43, A44, A59: D1 Opt[T] required by default across 1, 15, 16 fields
# and all forced strategies.
# ---------------------------------------------------------------------------
type
  Opt1 {.serde.} = object
    age: Opt[int]

  Opt15 {.serde.} = object
    age: Opt[int]
    f1 {.defaultValue: 0.}: int
    f2 {.defaultValue: 0.}: int
    f3 {.defaultValue: 0.}: int
    f4 {.defaultValue: 0.}: int
    f5 {.defaultValue: 0.}: int
    f6 {.defaultValue: 0.}: int
    f7 {.defaultValue: 0.}: int
    f8 {.defaultValue: 0.}: int
    f9 {.defaultValue: 0.}: int
    f10 {.defaultValue: 0.}: int
    f11 {.defaultValue: 0.}: int
    f12 {.defaultValue: 0.}: int
    f13 {.defaultValue: 0.}: int
    f14 {.defaultValue: 0.}: int

  Opt16 {.serde.} = object
    age: Opt[int]
    f1 {.defaultValue: 0.}: int
    f2 {.defaultValue: 0.}: int
    f3 {.defaultValue: 0.}: int
    f4 {.defaultValue: 0.}: int
    f5 {.defaultValue: 0.}: int
    f6 {.defaultValue: 0.}: int
    f7 {.defaultValue: 0.}: int
    f8 {.defaultValue: 0.}: int
    f9 {.defaultValue: 0.}: int
    f10 {.defaultValue: 0.}: int
    f11 {.defaultValue: 0.}: int
    f12 {.defaultValue: 0.}: int
    f13 {.defaultValue: 0.}: int
    f14 {.defaultValue: 0.}: int
    f15 {.defaultValue: 0.}: int

assert "dispatch=linear construct=direct" in ssPlanDump((Opt1, ))
assert "dispatch=switch construct=direct" in ssPlanDump((Opt15, ))
assert "dispatch=switch construct=batch groups=1" in ssPlanDump((Opt16, ))
assert "missing=required" in ssPlanDump((Opt1, ))
assert "missing=required" in ssPlanDump((Opt16, ))

template checkOptD1(T: untyped; hints: untyped) {.untyped.} =
  block:
    # Missing key -> missingField /age
    var dEmpty = NullReader()
    let e = rejected(decodeNullWith(dEmpty, T, hints))
    assert e.kind == missingField and e.path == "/age"

    # Explicit null -> none[int]()
    var dNull = NullReader(keys: @["age"], vals: @[vNull()])
    let rNull = must(decodeNullWith(dNull, T, hints))
    assert rNull.age.isNone

    # Explicit 25 -> some(25)
    var dVal = NullReader(keys: @["age"], vals: @[vInt(25)])
    let rVal = must(decodeNullWith(dVal, T, hints))
    assert rVal.age.isSome and rVal.age.get(0) == 25

proc testD1() =
  checkOptD1(Opt1, "linear,direct")
  checkOptD1(Opt1, "switch,batch,grouped")
  checkOptD1(Opt15, "switch,direct")
  checkOptD1(Opt15, "switch,batch,grouped")
  checkOptD1(Opt16, "switch,direct")
  checkOptD1(Opt16, "switch,batch,ungrouped")
  checkOptD1(Opt16, "switch,batch,grouped")

  # A43 / A44: writing none keeps key with null; writing some(25) keeps key with 25
  var wNone = NullWriter()
  assert must(encode(wNone, Opt1(age: none[int]()))) == @["age"]
  assert wNone.vals.len == 1 and wNone.vals[0].kind == vkNull

  var wSome = NullWriter()
  assert must(encode(wSome, Opt1(age: some(25)))) == @["age"]
  assert wSome.vals.len == 1 and wSome.vals[0].kind == vkInt and wSome.vals[0].i == 25

# ---------------------------------------------------------------------------
# A45 & A22: defaultWith on Opt[int] and explicit null into int with default.
# ---------------------------------------------------------------------------
var ageCalls = 0
proc makeAge(): Opt[int] =
  inc ageCalls
  some(25)

var intCalls = 0
proc makeInt(): int =
  inc intCalls
  99

type
  OptDefault {.serde.} = object
    age {.defaultWith(makeAge).}: Opt[int]

  IntDefault {.serde.} = object
    n {.defaultWith(makeInt).}: int

proc testA45AndA22() =
  # A45: missing key -> some(25) with 1 factory call
  ageCalls = 0
  var dMiss = NullReader()
  let rMiss = must(decode(dMiss, OptDefault))
  assert rMiss.age.isSome and rMiss.age.get(0) == 25 and ageCalls == 1

  # A45: explicit null -> none with 0 factory calls
  ageCalls = 0
  var dNull = NullReader(keys: @["age"], vals: @[vNull()])
  let rNull = must(decode(dNull, OptDefault))
  assert rNull.age.isNone and ageCalls == 0

  # A45: writing none keeps key with null
  var w = NullWriter()
  assert must(encode(w, OptDefault(age: none[int]()))) == @["age"]
  assert w.vals.len == 1 and w.vals[0].kind == vkNull

  # A22: explicit null into int with default -> wrongType /n, 0 factory calls
  intCalls = 0
  var dBad = NullReader(keys: @["n"], vals: @[vNull()])
  let eBad = rejected(decode(dBad, IntDefault))
  assert eBad.kind == wrongType and eBad.path == "/n" and intCalls == 0

# ---------------------------------------------------------------------------
# A21, A46, A62: omitNone for Opt[int] and Opt[Opt[int]], positional reject,
# and Postcard/Packed Opt[Opt[int]] without omitNone preserving [1, 0].
# ---------------------------------------------------------------------------
type
  OmitOpt {.serde.} = object
    id: int
    age {.omitNone.}: Opt[int]

  OmitNestedOpt {.serde.} = object
    age {.omitNone.}: Opt[Opt[int]]

  PlainNestedOpt {.serde.} = object
    age: Opt[Opt[int]]

assert "missing=omitNone" in ssPlanDump((OmitOpt, ))
assert "namedOnly=true" in ssPlanDump((OmitOpt, ))

proc testOmitNone() =
  # A21 / A46: none omitted on write; missing restores none; explicit null -> none; some(25) -> 25
  var wNone = NullWriter()
  assert must(encode(wNone, OmitOpt(id: 1, age: none[int]()))) == @["id"]

  var wSome = NullWriter()
  assert must(encode(wSome, OmitOpt(id: 1, age: some(25)))) == @["id", "age"]
  assert wSome.vals.len == 2 and wSome.vals[1].kind == vkInt and wSome.vals[1].i == 25

  var dMiss = NullReader(keys: @["id"], vals: @[vInt(1)])
  let rMiss = must(decode(dMiss, OmitOpt))
  assert rMiss.id == 1 and rMiss.age.isNone

  var dNull = NullReader(keys: @["id", "age"], vals: @[vInt(1), vNull()])
  let rNull = must(decode(dNull, OmitOpt))
  assert rNull.id == 1 and rNull.age.isNone

  var dVal = NullReader(keys: @["id", "age"], vals: @[vInt(1), vInt(25)])
  let rVal = must(decode(dVal, OmitOpt))
  assert rVal.id == 1 and rVal.age.isSome and rVal.age.get(0) == 25

  # Type error does NOT trigger restore
  var dWrong = NullReader(keys: @["id", "age"], vals: @[vInt(1), vStr("bad")])
  let eWrong = rejected(decode(dWrong, OmitOpt))
  assert eWrong.kind == wrongType and eWrong.path == "/age"

  # Positional layout rejected for omitNone (both write and read)
  var pw = PackedWriter()
  assert rejected(encode(pw, OmitOpt(id: 1, age: some(25)))).kind == unsupportedValue
  var pr = reader([1'u8, 1, 25])
  assert rejected(decode(pr, OmitOpt)).kind == unsupportedValue

  # A62: omitNone on Opt[Opt[int]]
  var wnNone = NullWriter()
  assert must(encode(wnNone, OmitNestedOpt(age: none[Opt[int]]()))) == @[]

  var dnMiss = NullReader()
  assert must(decode(dnMiss, OmitNestedOpt)).age.isNone

  # some(none) passes through outer Opt codec -> unsupportedValue /age (NOT erased to null!)
  var wnSomeNone = NullWriter()
  let eSomeNone = rejected(encode(wnSomeNone, OmitNestedOpt(age: some(none[int]()))))
  assert eSomeNone.kind == unsupportedValue and eSomeNone.path == "/age"

  # some(some(25)) writes 25 and decodes back to some(some(25))
  var wnSomeSome = NullWriter()
  assert must(encode(wnSomeSome, OmitNestedOpt(age: some(some(25))))) == @["age"]
  assert wnSomeSome.vals.len == 1 and wnSomeSome.vals[0].kind == vkInt and wnSomeSome.vals[0].i == 25
  var dnSomeSome = NullReader(keys: @["age"], vals: @[vInt(25)])
  let rnSomeSome = must(decode(dnSomeSome, OmitNestedOpt))
  assert rnSomeSome.age.isSome and rnSomeSome.age.get(none[int]()).isSome and
      rnSomeSome.age.get(none[int]()).get(0) == 25

  # Without omitNone, positional adapter preserves [1, 0] for some(none)
  var ppw = PackedWriter()
  let raw = must(encode(ppw, PlainNestedOpt(age: some(none[int]()))))
  assert raw == @[1'u8, 0]
  var ppr = reader(raw)
  let rpp = must(decode(ppr, PlainNestedOpt))
  assert rpp.age.isSome and rpp.age.get(some(99)).isNone

# ---------------------------------------------------------------------------
# A60: Generic Normal[Opt[int]] and 3 independent bool selectors with age only
# in first active branch, comparing DirectConstruct and SharedChoiceConstruct.
# ---------------------------------------------------------------------------
type
  Normal[T] {.serde.} = object
    case a: bool
    of true: age: T
    of false: discard
    case b: bool
    of true: vb: int
    of false: discard
    case c: bool
    of true: vc: int
    of false: discard

assert "construct=shared" in ssPlanDump((Normal[Opt[int]], ))

template checkA60(hints: untyped) {.untyped.} =
  block:
    # Active first branch without age -> missingField /age
    var d1 = NullReader(keys: @["a", "b", "c"], vals: @[vBool(true), vBool(false), vBool(false)])
    let e1 = rejected(decodeNullWith(d1, Normal[Opt[int]], hints))
    assert e1.kind == missingField and e1.path == "/age"

    # Inactive first branch without age -> OK
    var d2 = NullReader(keys: @["a", "b", "c"], vals: @[vBool(false), vBool(false), vBool(false)])
    let r2 = must(decodeNullWith(d2, Normal[Opt[int]], hints))
    assert not r2.a

    # Inactive first branch WITH age -> invalidValue /age
    var d3 = NullReader(keys: @["a", "b", "c", "age"], vals: @[vBool(false), vBool(false), vBool(false), vNull()])
    let e3 = rejected(decodeNullWith(d3, Normal[Opt[int]], hints))
    assert e3.kind == invalidValue and e3.path == "/age"

proc testA60() =
  checkA60("direct")
  checkA60("shared")

# ---------------------------------------------------------------------------
# A61: Required field before failing factory, and failing factory BEFORE selector
# when an inactive branch payload was supplied.
# ---------------------------------------------------------------------------
var earlyCalls = 0
proc failEarly(): int {.raises: SerdeFailure.} =
  inc earlyCalls
  reject(invalidValue, "early failed")

var laterCalls = 0
proc failLater(): int {.raises: SerdeFailure.} =
  inc laterCalls
  reject(invalidValue, "later failed")

type
  ReqBeforeFactory {.serde.} = object
    first: int
    later {.defaultWith(failLater).}: int

  EarlyBeforeCase {.serde.} = object
    early {.defaultWith(failEarly).}: int
    case flag: bool
    of true: payload: int
    of false: discard

proc testA61() =
  # Required before failing factory -> missingField /first, 0 calls
  laterCalls = 0
  var d1 = NullReader()
  let e1 = rejected(decode(d1, ReqBeforeFactory))
  assert e1.kind == missingField and e1.path == "/first" and laterCalls == 0

  # Failing factory BEFORE selector with supplied inactive payload -> invalidValue /payload, 0 calls
  earlyCalls = 0
  var d2 = NullReader(keys: @["flag", "payload"], vals: @[vBool(false), vInt(7)])
  let e2 = rejected(decode(d2, EarlyBeforeCase))
  assert e2.kind == invalidValue and e2.path == "/payload" and earlyCalls == 0

  # Without inactive payload -> 1 call and invalidValue /early
  earlyCalls = 0
  var d3 = NullReader(keys: @["flag"], vals: @[vBool(false)])
  let e3 = rejected(decode(d3, EarlyBeforeCase))
  assert e3.kind == invalidValue and e3.path == "/early" and earlyCalls == 1

# ---------------------------------------------------------------------------
# A106: Positional variant without conditional omission — wrong width is NEVER
# masked by default; false/none/""/0 all roundtrip as present data.
# ---------------------------------------------------------------------------
type
  ShortPosReader = object
    vals: seq[int64]
    pos: int

proc readBool*(r: var ShortPosReader): bool {.raises: SerdeFailure.} = r.readInt() != 0
proc readInt*(r: var ShortPosReader): int64 {.raises: SerdeFailure.} =
  if r.pos >= r.vals.len: reject(invalidSyntax, "eof")
  result = r.vals[r.pos]
  inc r.pos
proc readString*(r: var ShortPosReader): string = ""
proc readPresence*(r: var ShortPosReader): bool {.raises: SerdeFailure.} = r.readBool()
proc openSeq*(r: var ShortPosReader): ContainerSize = ExactCount(length: 0)
proc nextElement*(r: var ShortPosReader; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq*(r: var ShortPosReader) = discard
proc openRecord*(r: var ShortPosReader) = discard
proc nextField*(r: var ShortPosReader; index: RecordPosition; count: int): FieldKey =
  if r.pos >= r.vals.len: return NoField()
  result = ByIndex(index: index)
proc closeRecord*(r: var ShortPosReader) = discard
proc finishRead*(r: var ShortPosReader) = discard

var posDefCalls = 0
proc makePosDef(): int =
  inc posDefCalls
  77

type
  PosWithDefault {.serde.} = object
    a: int
    b {.defaultWith(makePosDef).}: int

  PosData {.serde.} = object
    flag: bool
    maybe: Opt[int]
    text: string
    num: int

  PosVariant {.serde.} = object
    case active: bool
    of true:
      val {.defaultWith(makePosDef).}: int
      maybe: Opt[int]
      text: string
    of false:
      offVal {.defaultWith(makePosDef).}: int

proc testA106() =
  # Wrong positional width (1 instead of 2) is NEVER masked by defaultWith on b
  posDefCalls = 0
  var sr = ShortPosReader(vals: @[10'i64])
  let e = rejected(decode(sr, PosWithDefault))
  assert e.kind == invalidValue and posDefCalls == 0

  # Positional variant: wrong width (short on active=true: 1 payload instead of 3)
  # is NEVER masked by defaultWith (0 calls).
  posDefCalls = 0
  var svShort = ShortPosReader(vals: @[1'i64, 5])
  let evShort = rejected(decode(svShort, PosVariant))
  assert evShort.kind == invalidValue and posDefCalls == 0

  # Positional variant: extra/inactive trailing index on active=false (2 payloads instead of 1)
  # is rejected before any default runs.
  posDefCalls = 0
  var svExtra = ShortPosReader(vals: @[0'i64, 9, 10])
  let evExtra = rejected(decode(svExtra, PosVariant))
  assert evExtra.kind == unknownField and posDefCalls == 0

  # Positional variant: active=true with zero/none/"" and active=false with 0 all roundtrip as data.
  var pwv1 = PackedWriter()
  let vTrue = PosVariant(active: true, val: 0, maybe: none[int](), text: "")
  let bTrue = must(encode(pwv1, vTrue))
  var prv1 = reader(bTrue)
  let gTrue = must(decode(prv1, PosVariant))
  assert gTrue.active and gTrue.val == 0 and gTrue.maybe.isNone and gTrue.text == ""

  var pwv2 = PackedWriter()
  let vFalse = PosVariant(active: false, offVal: 0)
  let bFalse = must(encode(pwv2, vFalse))
  var prv2 = reader(bFalse)
  let gFalse = must(decode(prv2, PosVariant))
  assert not gFalse.active and gFalse.offVal == 0

  # All zero/false/none/"" values survive positional roundtrip as data
  var pw = PackedWriter()
  let orig = PosData(flag: false, maybe: none[int](), text: "", num: 0)
  let bytes = must(encode(pw, orig))
  var pr = reader(bytes)
  let got = must(decode(pr, PosData))
  assert not got.flag and got.maybe.isNone and got.text == "" and got.num == 0

testA18()
testA19()
testD1()
testA45AndA22()
testOmitNone()
testA60()
testA61()
testA106()
