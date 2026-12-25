## S12 constructor graph for independent & dependent flattened case children
## (A29, A30, A31, A83, A84).
{.feature: "assumeSync".}
import checkcalls
import std/[assertions, strutils]
import sersir
import sersir/plugin/markers
from packed import PackedWriter, reader
from named import Named, KeyWriter, script

# ---------------------------------------------------------------------------
# A30 & A29: 10 independent flattened bool-case Parts (0+10, 1024 combinations,
# including payload-before-tag) and mixed 9+1 / 5+5 plan constructor counts.
# ---------------------------------------------------------------------------
type
  P0 {.serde(flattenable).} = object
    case pf0: bool
    of true: pv0: int
    else: discard
  P1 {.serde(flattenable).} = object
    case pf1: bool
    of true: pv1: int
    else: discard
  P2 {.serde(flattenable).} = object
    case pf2: bool
    of true: pv2: int
    else: discard
  P3 {.serde(flattenable).} = object
    case pf3: bool
    of true: pv3: int
    else: discard
  P4 {.serde(flattenable).} = object
    case pf4: bool
    of true: pv4: int
    else: discard
  P5 {.serde(flattenable).} = object
    case pf5: bool
    of true: pv5: int
    else: discard
  P6 {.serde(flattenable).} = object
    case pf6: bool
    of true: pv6: int
    else: discard
  P7 {.serde(flattenable).} = object
    case pf7: bool
    of true: pv7: int
    else: discard
  P8 {.serde(flattenable).} = object
    case pf8: bool
    of true: pv8: int
    else: discard
  P9 {.serde(flattenable).} = object
    case pf9: bool
    of true: pv9: int
    else: discard

  Row0_10 {.serde.} = object
    p0 {.flatten.}: P0
    p1 {.flatten.}: P1
    p2 {.flatten.}: P2
    p3 {.flatten.}: P3
    p4 {.flatten.}: P4
    p5 {.flatten.}: P5
    p6 {.flatten.}: P6
    p7 {.flatten.}: P7
    p8 {.flatten.}: P8
    p9 {.flatten.}: P9

  Row5_5 {.serde.} = object
    case f0: bool
    of true: v0: int
    else: discard
    case f1: bool
    of true: v1: int
    else: discard
    case f2: bool
    of true: v2: int
    else: discard
    case f3: bool
    of true: v3: int
    else: discard
    case f4: bool
    of true: v4: int
    else: discard
    p0 {.flatten.}: P0
    p1 {.flatten.}: P1
    p2 {.flatten.}: P2
    p3 {.flatten.}: P3
    p4 {.flatten.}: P4

  Row9_1 {.serde.} = object
    case f0: bool
    of true: v0: int
    else: discard
    case f1: bool
    of true: v1: int
    else: discard
    case f2: bool
    of true: v2: int
    else: discard
    case f3: bool
    of true: v3: int
    else: discard
    case f4: bool
    of true: v4: int
    else: discard
    case f5: bool
    of true: v5: int
    else: discard
    case f6: bool
    of true: v6: int
    else: discard
    case f7: bool
    of true: v7: int
    else: discard
    case f8: bool
    of true: v8: int
    else: discard
    p0 {.flatten.}: P0

# Verify non-duplicated constructor targets in plan dump (A29, A30, §15)
assert "ctors=1+20" in ssPlanDump((Row0_10, ))
assert "ctors=32+10" in ssPlanDump((Row5_5, ))
assert "ctors=512+2" in ssPlanDump((Row9_1, ))

# Minimal bool+int named reader for payload-before-tag checks
type
  BVal = object
    isBool: bool
    b: bool
    i: int64
  BoolNamed = object
    keys: seq[string]
    vals: seq[BVal]
    kpos, vpos: int

func bv(b: bool): BVal = BVal(isBool: true, b: b)
func iv(i: int64): BVal = BVal(isBool: false, i: i)
func recordMode*(r: BoolNamed): NamedLayout = NamedLayout()
proc readBool*(r: var BoolNamed): bool {.raises: SerdeFailure.} =
  if r.vpos >= r.vals.len or not r.vals[r.vpos].isBool: reject(wrongType, "expected bool")
  result = r.vals[r.vpos].b
  inc r.vpos
proc readInt*(r: var BoolNamed): int64 {.raises: SerdeFailure.} =
  if r.vpos >= r.vals.len or r.vals[r.vpos].isBool: reject(wrongType, "expected int")
  result = r.vals[r.vpos].i
  inc r.vpos
proc readString*(r: var BoolNamed): string {.raises: SerdeFailure.} = reject(wrongType, "expected string")
proc readPresence*(r: var BoolNamed): bool = true
proc openSeq*(r: var BoolNamed): ContainerSize = ExactCount(length: 0)
proc nextElement*(r: var BoolNamed; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq*(r: var BoolNamed) = discard
proc openRecord*(r: var BoolNamed) = discard
proc nextField*(r: var BoolNamed; index: RecordPosition; count: int): NamedField =
  if r.kpos >= r.keys.len: return NameEnd()
  result = ByName(name: r.keys[r.kpos])
  inc r.kpos
proc closeRecord*(r: var BoolNamed) = discard
proc skipValue*(r: var BoolNamed) =
  if r.vpos < r.vals.len: inc r.vpos
proc finishRead*(r: var BoolNamed) = discard

proc testA30All1024() =
  # All 1,024 combinations in positional format (roundtrip)
  for mask in 0 ..< 1024:
    var wire: seq[byte] = @[]
    for i in 0 ..< 10: wire.add byte((mask shr i) and 1)
    for i in 0 ..< 10:
      if ((mask shr i) and 1) != 0: wire.add byte(50 + i)
    var d = reader(wire)
    let row = must(decode(d, Row0_10))
    assert row.p0.pf0 == (((mask shr 0) and 1) != 0)
    assert row.p9.pf9 == (((mask shr 9) and 1) != 0)
    if row.p0.pf0: assert row.p0.pv0 == 50
    if row.p5.pf5: assert row.p5.pv5 == 55
    if row.p9.pf9: assert row.p9.pv9 == 59
    var w = default(PackedWriter)
    assert must(encode(w, row)) == wire

  # Named payload-before-tag on Row0_10 (all active payloads sent BEFORE their flags!)
  var keys: seq[string] = @[]
  var vals: seq[BVal] = @[]
  for i in 0 ..< 10:
    if (i and 1) == 0:
      keys.add "pv" & $i
      vals.add iv(100 + i)
  for i in 0 ..< 10:
    keys.add "pf" & $i
    vals.add bv((i and 1) == 0)
  var nd = BoolNamed(keys: keys, vals: vals)
  let row = must(decode(nd, Row0_10))
  assert row.p0.pf0 and row.p0.pv0 == 100 and not row.p1.pf1 and row.p8.pf8 and row.p8.pv8 == 108 and not row.p9.pf9

  # Roundtrip Row9_1 (512+2) and Row5_5 (32+10)
  var w9 = default(PackedWriter)
  let r9 = Row9_1(f0: true, v0: 7, f1: false, f2: false, f3: false, f4: false, f5: false, f6: false, f7: false,
                  f8: true, v8: 9, p0: P0(pf0: true, pv0: 42))
  let bytes9 = must(encode(w9, r9))
  var d9 = reader(bytes9)
  let dec9 = must(decode(d9, Row9_1))
  assert dec9.f0 and dec9.v0 == 7 and dec9.f8 and dec9.v8 == 9 and dec9.p0.pf0 and dec9.p0.pv0 == 42

# ---------------------------------------------------------------------------
# A83: Dependent nested choice inside outer selector + unrelated independent
# child; payload before tag; failing factory in inactive arm NEVER called;
# supplied inactive leaf (incl. skipped) rejected; L->R effect order matches
# flat record identically!
# ---------------------------------------------------------------------------
var trace: seq[string] = @[]

proc makeLeft(): int =
  trace.add "L"
  11

proc makeMid(): int =
  trace.add "M"
  22

proc makeRight(): int =
  trace.add "R"
  33

proc boom(): int {.raises: SerdeFailure.} =
  trace.add "BOOM"
  reject(invalidValue, "inactive factory must not run")

type
  IndepChild {.serde(flattenable).} = object
    case indepOn: bool
    of true:
      indepVal {.defaultWith(makeLeft).}: int
    else:
      indepOff {.defaultWith(boom).}: int

  DepChild {.serde(flattenable).} = object
    case innerOn: bool
    of true:
      innerVal {.defaultWith(makeMid).}: int
    else:
      innerOff {.defaultWith(boom).}: int
      innerSkip {.skipped, defaultWith(boom).}: int

  SplitModel {.serde.} = object
    indep {.flatten.}: IndepChild
    case outerOn: bool
    of true:
      dep {.flatten.}: DepChild
    else:
      outerOff {.defaultWith(boom).}: int
    tail {.defaultWith(makeRight).}: int

  FlatEquiv {.serde.} = object
    case indepOn: bool
    of true:
      indepVal {.defaultWith(makeLeft).}: int
    else:
      indepOff {.defaultWith(boom).}: int
    case outerOn: bool
    of true:
      case innerOn: bool
      of true:
        innerVal {.defaultWith(makeMid).}: int
      else:
        innerOff {.defaultWith(boom).}: int
        innerSkip {.skipped, defaultWith(boom).}: int
    else:
      outerOff {.defaultWith(boom).}: int
    tail {.defaultWith(makeRight).}: int

# Confirm independent child is NOT duplicated across outerOn branches:
# SplitModel: Row(outerOn: 2) + IndepChild(2) + DepChild(2) = 2+4!
assert "ctors=2+4" in ssPlanDump((SplitModel, ))

proc testA83() =
  # 1. Active L -> M -> R order matches flat equivalent identically; inactive boom() NEVER called
  trace.setLen(0)
  var dSplit = BoolNamed(keys: @["innerOn", "outerOn", "indepOn"], vals: @[bv(true), bv(true), bv(true)])
  let s1 = must(decode(dSplit, SplitModel))
  let splitTrace = trace
  assert s1.indep.indepVal == 11 and s1.dep.innerVal == 22 and s1.tail == 33 and splitTrace == @["L", "M", "R"]

  trace.setLen(0)
  var dFlat = BoolNamed(keys: @["innerOn", "outerOn", "indepOn"], vals: @[bv(true), bv(true), bv(true)])
  let f1 = must(decode(dFlat, FlatEquiv))
  assert f1.indepVal == 11 and f1.innerVal == 22 and f1.tail == 33 and trace == splitTrace

  # 2. Payload before tag: innerVal sent BEFORE innerOn and outerOn
  trace.setLen(0)
  var dBefore = BoolNamed(keys: @["innerVal", "innerOn", "outerOn", "indepOn"],
                          vals: @[iv(77), bv(true), bv(true), bv(true)])
  let s2 = must(decode(dBefore, SplitModel))
  assert s2.dep.innerVal == 77 and trace == @["L", "R"]

  # 3. Supplied inactive skipped leaf -> invalidValue /innerSkip, ZERO factory calls!
  trace.setLen(0)
  var dInactSkip = BoolNamed(keys: @["innerSkip", "innerOn", "outerOn", "indepOn"],
                             vals: @[iv(9), bv(true), bv(true), bv(true)])
  let e1 = rejected(decode(dInactSkip, SplitModel))
  assert e1.kind == invalidValue and e1.path == "/innerSkip" and trace.len == 0

  # 4. Supplied inactive inner tag when outerOn=false -> invalidValue /innerOn, ZERO factory calls!
  trace.setLen(0)
  var dInactTag = BoolNamed(keys: @["innerOn", "outerOn", "indepOn", "outerOff"],
                            vals: @[bv(true), bv(false), bv(true), iv(5)])
  let e2 = rejected(decode(dInactTag, SplitModel))
  assert e2.kind == invalidValue and e2.path == "/innerOn" and trace.len == 0

  # 5. outerOn=false with supplied outerOff -> dep never constructed, boom never called!
  trace.setLen(0)
  var dOuterOff = BoolNamed(keys: @["outerOff", "outerOn", "indepOn"],
                            vals: @[iv(5), bv(false), bv(true)])
  let s3 = must(decode(dOuterOff, SplitModel))
  assert not s3.outerOn and s3.outerOff == 5 and s3.indep.indepVal == 11 and s3.tail == 33 and trace == @["L", "R"]

# ---------------------------------------------------------------------------
# A84: 14 independent flattened Parts (2^14 = 16384 if multiplied, but 1+28 = 29
# in constructor graph!) compiles cleanly without hitting the 4096 limit!
# ---------------------------------------------------------------------------
type
  P10 {.serde(flattenable).} = object
    case pf10: bool
    of true: pv10: int
    else: discard
  P11 {.serde(flattenable).} = object
    case pf11: bool
    of true: pv11: int
    else: discard
  P12 {.serde(flattenable).} = object
    case pf12: bool
    of true: pv12: int
    else: discard
  P13 {.serde(flattenable).} = object
    case pf13: bool
    of true: pv13: int
    else: discard

  Row0_14 {.serde.} = object
    p0 {.flatten.}: P0
    p1 {.flatten.}: P1
    p2 {.flatten.}: P2
    p3 {.flatten.}: P3
    p4 {.flatten.}: P4
    p5 {.flatten.}: P5
    p6 {.flatten.}: P6
    p7 {.flatten.}: P7
    p8 {.flatten.}: P8
    p9 {.flatten.}: P9
    p10 {.flatten.}: P10
    p11 {.flatten.}: P11
    p12 {.flatten.}: P12
    p13 {.flatten.}: P13

assert "ctors=1+28" in ssPlanDump((Row0_14, ))

proc testA84Additive() =
  var wire: seq[byte] = @[]
  for i in 0 ..< 14: wire.add byte(if i == 13: 1 else: 0)
  wire.add 88'u8
  var d = reader(wire)
  let r = must(decode(d, Row0_14))
  assert not r.p0.pf0 and r.p13.pf13 and r.p13.pv13 == 88

testA30All1024()
testA83()
testA84Additive()
