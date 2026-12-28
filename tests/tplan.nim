{.feature: "assumeSync".}
import checkcalls
import std/[assertions, strutils]
import sersir
import sersir/plugin/markers
import named
from packed import PackedWriter, reader

type ScriptReader = typeof(script(@[], @[]))

# Helper to invoke the internal plan-driven reader under an explicit strategy hint.
template decodeWith(d, T, hints: untyped): untyped {.untyped.} =
  block:
    proc run(r: var ScriptReader): T {.raises: SerdeFailure.} =
      ssReadBodyWith((T, ), "", hints, CodecSite[T], (r, result), (ScriptReader, ))
      r.finishRead()
    run(d)

# A103: record -> alias -> default and a flattened child.
var trace = ""
proc makeLeft(): int =
  trace.add "L"
  result = 10

proc makeRight(): int =
  trace.add "R"
  result = 20

type
  FlatChild {.serde(flattenable).} = object
    leaf {.aliases("old_leaf"), defaultWith(makeRight).}: int

  PlanModel {.serde(renameAll(SnakeCase)).} = object
    userId {.aliases("id", SnakeCase).}: int
    leftVal {.defaultWith(makeLeft).}: int
    child {.flatten.}: FlatChild
    extra: int

# 1. Verify full plan dumps genuinely switch dispatch, construction, and storage strategies.
const
  fullLinearDirect = ssPlanDump((PlanModel, ), "linear,direct")
  fullSwitchDirect = ssPlanDump((PlanModel, ), "switch,direct")
  fullSwitchBatch = ssPlanDump((PlanModel, ), "switch,batch,ungrouped")
  fullSwitchGrouped = ssPlanDump((PlanModel, ), "switch,batch,grouped")

assert "dispatch=linear construct=direct groups=0" in fullLinearDirect
assert "dispatch=switch construct=direct groups=0" in fullSwitchDirect
assert "dispatch=switch construct=batch groups=0" in fullSwitchBatch
assert "dispatch=switch construct=batch groups=1" in fullSwitchGrouped
assert "storage=group:0[0]" in fullSwitchGrouped
assert "label=PlanModel.userId" in fullLinearDirect
assert "label=PlanModel.child.leaf" in fullLinearDirect
assert "inputs=[user_id,id]" in fullLinearDirect

# 2. Verify semantic projection (FieldId, schema kind, paths, order, gates, owner) is identical across all strategies.
const
  semDefault = ssPlanDump((PlanModel, ), "semantic")
  semLinearDirect = ssPlanDump((PlanModel, ), "semantic,linear,direct")
  semSwitchDirect = ssPlanDump((PlanModel, ), "semantic,switch,direct")
  semSwitchBatch = ssPlanDump((PlanModel, ), "semantic,switch,batch,ungrouped")
  semSwitchGrouped = ssPlanDump((PlanModel, ), "semantic,switch,batch,grouped")

assert semDefault == semLinearDirect
assert semDefault == semSwitchDirect
assert semDefault == semSwitchBatch
assert semDefault == semSwitchGrouped

# 3. Verify identical runtime values, error kind/path, and factory call order/count across forced strategies.
template checkPlanModel(hints: untyped) {.untyped.} =
  block:
    # Full decode with alias and defaults: L then R in declaration order.
    trace = ""
    var d1 = script(@["id", "extra"], @[7, 99])
    let v1 = must(decodeWith(d1, PlanModel, hints))
    assert v1.userId == 7 and v1.leftVal == 10 and v1.child.leaf == 20 and v1.extra == 99
    assert trace == "LR"

    # Missing earlier required key (userId): must stop before invoking makeLeft/makeRight.
    trace = ""
    var d2 = script(@["extra"], @[99])
    let e2 = rejected(decodeWith(d2, PlanModel, hints))
    assert e2.kind == missingField and e2.path == "/user_id"
    assert trace == ""

    # Missing later required key (extra): earlier default factories run once, then missingField /extra.
    trace = ""
    var d3 = script(@["id"], @[7])
    let e3 = rejected(decodeWith(d3, PlanModel, hints))
    assert e3.kind == missingField and e3.path == "/extra"
    assert trace == "LR"

    # Duplicate via alias reports actual second spelling.
    trace = ""
    var d4 = script(@["user_id", "id"], @[1, 2])
    let e4 = rejected(decodeWith(d4, PlanModel, hints))
    assert e4.kind == duplicateField and e4.path == "/id"
    assert trace == ""

proc runPlanTests() =
  checkPlanModel("linear,direct")
  checkPlanModel("switch,direct")
  checkPlanModel("switch,batch,ungrouped")
  checkPlanModel("switch,batch,grouped")

runPlanTests()

# A103: model without default(T) constructs completely in both direct and batch strategies.
type
  NoDefault = object
    v: int

proc default*(t: typedesc[NoDefault]): NoDefault {.error: "NoDefault has no default".}

proc serialize*[S: Serializer](s: var S; x: NoDefault) {.raises: SerdeFailure.} =
  serialize(s, x.v)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[NoDefault]): NoDefault {.raises: SerdeFailure.} =
  NoDefault(v: deserialize(d, int))

type
  StrictRecord {.serde.} = object
    a: NoDefault
    b: int
    c: NoDefault

proc runStrictTests() =
  var sd1 = script(@["a", "b", "c"], @[1, 2, 3])
  let sr1 = must(decodeWith(sd1, StrictRecord, "linear,direct"))
  assert sr1.a.v == 1 and sr1.b == 2 and sr1.c.v == 3

  var sd2 = script(@["a", "b", "c"], @[4, 5, 6])
  let sr2 = must(decodeWith(sd2, StrictRecord, "switch,batch,grouped"))
  assert sr2.a.v == 4 and sr2.b == 5 and sr2.c.v == 6

runStrictTests()

# A23: boundary sizes 4/5 fields, 15/16 fields, 7/8 identical scalars.
var callCount = 0
proc nextDefault(): int =
  inc callCount
  result = 100 + callCount

type
  FourFields {.serde.} = object
    f0: int
    f1 {.defaultWith(nextDefault).}: int
    f2: int
    f3 {.defaultWith(nextDefault).}: int

  FiveFields {.serde.} = object
    f0: int
    f1 {.defaultWith(nextDefault).}: int
    f2: int
    f3 {.defaultWith(nextDefault).}: int
    f4: int

  SevenScalars {.serde.} = object
    s0, s1, s2, s3, s4, s5, s6: int
    tail: string

  EightScalars {.serde.} = object
    s0, s1, s2, s3, s4, s5, s6, s7: int
    tail: string

  FifteenFields {.serde.} = object
    f0: int
    f1 {.defaultWith(nextDefault).}: int
    f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12, f13, f14: int

  SixteenFields {.serde.} = object
    f0: int
    f1 {.defaultWith(nextDefault).}: int
    f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12, f13, f14, f15: int

# Check automatic heuristic boundaries in plan dump.
assert "dispatch=linear" in ssPlanDump((FourFields, ))
assert "dispatch=switch" in ssPlanDump((FiveFields, ))
assert "construct=direct" in ssPlanDump((FifteenFields, ))
assert "construct=batch" in ssPlanDump((SixteenFields, ))
assert "groups=1" in ssPlanDump((SixteenFields, ))
assert "groups=0" in ssPlanDump((SevenScalars, ), "batch")
assert "groups=1" in ssPlanDump((EightScalars, ), "batch")

# Semantic invariance across forced strategies on every boundary model.
assert ssPlanDump((FourFields, ), "semantic,linear,direct") ==
    ssPlanDump((FourFields, ), "semantic,switch,batch,grouped")
assert ssPlanDump((FiveFields, ), "semantic,linear,direct") ==
    ssPlanDump((FiveFields, ), "semantic,switch,batch,grouped")
assert ssPlanDump((SevenScalars, ), "semantic,direct") ==
    ssPlanDump((SevenScalars, ), "semantic,batch,grouped")
assert ssPlanDump((EightScalars, ), "semantic,direct") ==
    ssPlanDump((EightScalars, ), "semantic,batch,grouped")
assert ssPlanDump((FifteenFields, ), "semantic,direct") ==
    ssPlanDump((FifteenFields, ), "semantic,batch,grouped")
assert ssPlanDump((SixteenFields, ), "semantic,direct") ==
    ssPlanDump((SixteenFields, ), "semantic,batch,grouped")

# Runtime parity at 4/5 boundary: missing f0 must not call nextDefault() in either strategy.
template checkBoundaryMissing(T: untyped; hints: untyped) {.untyped.} =
  block:
    callCount = 0
    var d = script(@["f2"], @[2])
    let err = rejected(decodeWith(d, T, hints))
    assert err.kind == missingField and err.path == "/f0"
    assert callCount == 0

proc buildKeys(n: int; skipIdx: int): seq[string] =
  result = @[]
  for i in 0 ..< n:
    if i != skipIdx: result.add "f" & $i

proc buildVals(n: int; skipIdx: int): seq[int] =
  result = @[]
  for i in 0 ..< n:
    if i != skipIdx: result.add i + 1

template checkWideDefaults(T: untyped; n: static[int]; hints: untyped) {.untyped.} =
  block:
    callCount = 0
    var d = script(buildKeys(n, 1), buildVals(n, 1))
    let v = must(decodeWith(d, T, hints))
    assert v.f0 == 1 and v.f1 == 101 and v.f2 == 3 and callCount == 1

template checkScalars(T: untyped; n: static[int]; hints: untyped) {.untyped.} =
  block:
    var keys: seq[string] = @[]
    var vals: seq[int] = @[]
    for i in 0 ..< n:
      keys.add "s" & $i
      vals.add i + 10
    keys.add "tail"
    var d = script(keys, vals, @["ok"])
    let v = must(decodeWith(d, T, hints))
    assert v.s0 == 10 and v.s6 == 16 and v.tail == "ok"

proc runBoundaryTests() =
  checkBoundaryMissing(FourFields, "linear,direct")
  checkBoundaryMissing(FourFields, "switch,batch,grouped")
  checkBoundaryMissing(FiveFields, "linear,direct")
  checkBoundaryMissing(FiveFields, "switch,batch,grouped")
  checkBoundaryMissing(FifteenFields, "linear,direct")
  checkBoundaryMissing(FifteenFields, "switch,batch,grouped")
  checkBoundaryMissing(SixteenFields, "linear,direct")
  checkBoundaryMissing(SixteenFields, "switch,batch,grouped")
  checkWideDefaults(FifteenFields, 15, "direct")
  checkWideDefaults(FifteenFields, 15, "batch,grouped")
  checkWideDefaults(SixteenFields, 16, "direct")
  checkWideDefaults(SixteenFields, 16, "batch,grouped")
  checkScalars(SevenScalars, 7, "direct")
  checkScalars(SevenScalars, 7, "batch,grouped")
  checkScalars(EightScalars, 8, "direct")
  checkScalars(EightScalars, 8, "batch,grouped")

runBoundaryTests()


# R1: validation and restore semantics live in SchemaPlan and stay identical
# across all dispatch and construction strategies (direct, shared, default).
var r1ValCalls = 0
proc r1Positive(x: int) {.raises: SerdeFailure.} =
  inc r1ValCalls
  if x < 0: reject(invalidValue, "must be non-negative")

var r1FactoryCalls = 0
proc r1NegDefault(): int =
  inc r1FactoryCalls
  result = -1

type
  R1Flag = enum
    r1Off, r1On
  R1Row {.deserialize.} = object
    ignored {.skipDeserializing, defaultValue: -1, validate(r1Positive).}: int
    skippedFactory {.skipDeserializing, defaultWith(r1NegDefault), validate(r1Positive).}: int
    active {.validate(r1Positive).}: int
    case a: R1Flag
    of r1On: x {.validate(r1Positive).}: int
    else: discard
    case b: R1Flag
    of r1On: y: int
    else: discard
    case c: R1Flag
    of r1On: z: int
    else: discard

  R1WriteExcluded {.serialize.} = object
    hidden {.skipSerializing, validate(r1Positive).}: int
    visible {.validate(r1Positive).}: int

const
  r1SemDirect = ssPlanDump((R1Row, ), "semantic,linear,direct")
  r1SemShared = ssPlanDump((R1Row, ), "semantic,switch,shared")
  r1SemDefault = ssPlanDump((R1Row, ), "semantic")

assert r1SemDirect == r1SemShared
assert r1SemDirect == r1SemDefault
assert "label=R1Row.ignored" in r1SemDefault
assert "read=false valRead=false restore=skipped" in r1SemDefault
assert "read=true valRead=true restore=required" in r1SemDefault
assert "construct=direct" in ssPlanDump((R1Row, ), "linear,direct")
assert "construct=shared" in ssPlanDump((R1Row, ), "linear,shared")
assert "construct=direct" in ssPlanDump((R1Row, ), "switch,direct")
assert "construct=shared" in ssPlanDump((R1Row, ), "switch,shared")
assert "construct=shared" in ssPlanDump((R1Row, ))
assert "write=false valWrite=false" in ssPlanDump((R1WriteExcluded, ), "semantic")
assert "write=true valWrite=true" in ssPlanDump((R1WriteExcluded, ), "semantic")

template checkR1Strategy(hints: untyped) {.untyped.} =
  block:
    # Skipped fields with negative defaults must NOT run validate(r1Positive).
    r1ValCalls = 0
    r1FactoryCalls = 0
    var d1 = script(@["active", "a", "b", "c"], @[5], @["r1Off", "r1Off", "r1Off"])
    let v1 = must(decodeWith(d1, R1Row, hints))
    assert v1.ignored == -1 and v1.skippedFactory == -1 and v1.active == 5
    assert r1ValCalls == 1 and r1FactoryCalls == 1

    # Active branch validated field runs r1Positive and rejects negative values at /x.
    r1ValCalls = 0
    r1FactoryCalls = 0
    var d2 = script(@["active", "a", "x", "b", "c"], @[5, -2], @["r1On", "r1Off", "r1Off"])
    let e2 = rejected(decodeWith(d2, R1Row, hints))
    assert e2.kind == invalidValue and e2.path == "/x"
    assert r1ValCalls == 2 and r1FactoryCalls == 1

    # Active non-branch validated field rejects negative value at /active.
    r1ValCalls = 0
    r1FactoryCalls = 0
    var d3 = script(@["active", "a", "b", "c"], @[-3], @["r1Off", "r1Off", "r1Off"])
    let e3 = rejected(decodeWith(d3, R1Row, hints))
    assert e3.kind == invalidValue and e3.path == "/active"
    assert r1ValCalls == 1 and r1FactoryCalls == 1

proc runR1ParityTests() =
  checkR1Strategy("linear,direct")
  checkR1Strategy("linear,shared")
  checkR1Strategy("switch,direct")
  checkR1Strategy("switch,shared")
  checkR1Strategy("default")

  # Write-side: skipSerializing field with negative value must NOT run validate(r1Positive).
  r1ValCalls = 0
  var w = default(KeyWriter)
  assert must(encode(w, R1WriteExcluded(hidden: -9, visible: 4))) == @["visible"]
  assert r1ValCalls == 1

  r1ValCalls = 0
  var w2 = default(KeyWriter)
  let ew = rejected(encode(w2, R1WriteExcluded(hidden: -9, visible: -1)))
  assert ew.kind == invalidValue and ew.path == "/visible"
  assert r1ValCalls == 1

runR1ParityTests()

type
  PlanBase {.deserialize.} = object of RootObj
    active {.validate(r1Positive).}: int
  PlanLayer {.deserialize.} = object of PlanBase
    extra {.defaultValue.}: int
  PlanLeaf {.deserialize.} = object of PlanLayer
    value {.defaultValue.}: int
  PlanChild {.deserialize(flattenable).} = object
    case flag: R1Flag
    of r1On: amount: int
    else: discard
  PlanParent {.deserialize.} = object of PlanLayer
    child {.flatten.}: PlanChild

template checkPublication(T, mode: untyped) {.untyped.} =
  block:
    proc readTo(r: var ScriptReader; dst: var T): bool {.raises: SerdeFailure.} =
      ssReadBodyWith((T, ), "", mode, CodecSite[T], (r, dst), (ScriptReader, ))
      return true
    assert ("construct=" & mode) in ssPlanDump((T, ), mode)
    var before = default(T)
    before.active = 17
    when T is PlanLeaf:
      var d = script(@["active"], @[-2])
    else:
      var d = script(@["active", "a", "b", "c"], @[-2], @["r1Off", "r1Off", "r1Off"])
    let e = rejected(readTo(d, before))
    assert e.kind == invalidValue and e.path == "/active" and before.active == 17

checkPublication(PlanLeaf, "direct")
checkPublication(PlanLeaf, "batch")
checkPublication(R1Row, "direct")
checkPublication(R1Row, "shared")

# A flattened choice requires child constructors even under a direct hint.
assert "construct=shared" in ssPlanDump((PlanParent, ), "direct")
var inherited = script(@["active", "extra", "flag", "amount"], @[7, 25, 42], @["r1On"])
let parent = must(decodeWith(inherited, PlanParent, "direct"))
assert parent.active == 7 and parent.extra == 25 and parent.child.flag == r1On and parent.child.amount == 42
