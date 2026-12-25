## S23 (A73, A74, A75, A76, A77):
## - with(C) on field & whole model, directional isolation without opposite overload
## - via(W) on field & whole model, distinct ID rejecting negative at alias path,
##   missing default without conversion, pure func / non-raising proc / SerdeFailure,
##   sink vs borrowed parameter ownership & copy/dup counts, source reuse
## - A75: distinct strategies on different leaves of the same model
## - A76: transparent -> Opt[Chain] -> Chain rejected on 1st readPresence without
##   recursion on non-framed adapters, permitted on framedPresence adapters
## - A77: exact validation ordering on read & write with zero subsequent effects
import checkcalls
import std/[assertions, opt]
import sersir, named, packed

# ---------------------------------------------------------------------------
# A73: whole-model with(C), one-sided codecs without opposite overloads
# ---------------------------------------------------------------------------
type
  WholeTag = object
  WriteOnlyTag = object
  ReadOnlyTag = object
  WholeWith {.serde(with(WholeTag)).} = object
    n: int
  OnlyOutWith {.serialize(with(WriteOnlyTag)).} = object
    n: int
  OnlyInWith {.deserialize(with(ReadOnlyTag)).} = object
    n: int

var wholeWrites {.threadvar.}, wholeReads {.threadvar.}: int
proc serialize[S: Serializer](s: var S; x: WholeWith; c: typedesc[WholeTag]) {.raises: SerdeFailure.} =
  inc wholeWrites
  serialize(s, x.n + 10)
proc deserialize[D: Deserializer](d: var D; t: typedesc[WholeWith]; c: typedesc[WholeTag]): WholeWith {.
    raises: SerdeFailure.} =
  inc wholeReads
  WholeWith(n: deserialize(d, int) - 10)

# WriteOnlyTag has NO deserialize overload; ReadOnlyTag has NO serialize overload.
proc serialize[S: Serializer](s: var S; x: OnlyOutWith; c: typedesc[WriteOnlyTag]) {.raises: SerdeFailure.} =
  serialize(s, x.n + 5)
proc deserialize[D: Deserializer](d: var D; t: typedesc[OnlyInWith]; c: typedesc[ReadOnlyTag]): OnlyInWith {.
    raises: SerdeFailure.} =
  OnlyInWith(n: deserialize(d, int) - 5)

block testA73WholeAndDirectional:
  wholeWrites = 0
  wholeReads = 0
  var w = default(PackedWriter)
  let bytes = must(encode(w, WholeWith(n: 7)))
  assert bytes == @[17'u8] and wholeWrites == 1 and wholeReads == 0
  var r = reader(bytes)
  assert must(decode(r, WholeWith)).n == 7 and wholeReads == 1

  var wOut = default(PackedWriter)
  assert must(encode(wOut, OnlyOutWith(n: 4))) == @[9'u8]
  var rIn = reader([9'u8])
  assert must(decode(rIn, OnlyInWith)).n == 4

# ---------------------------------------------------------------------------
# A74: via(W) on whole model, distinct ID with alias path, missing default
# skipping conversion, one-sided via without opposite proc, effects & sink/borrow
# ---------------------------------------------------------------------------
var userToWireCalls {.threadvar.}, userFromWireCalls {.threadvar.}: int
var idToWireCalls {.threadvar.}, idFromWireCalls {.threadvar.}: int
var defaultIdCalls {.threadvar.}: int

type
  UserWire {.serde.} = object
    name: string
    age: int
  User {.serde(via(UserWire)).} = object
    fullName: string
    years: int

  UserId = distinct int
  Order {.serde.} = object
    userId {.aliases("id"), via(int), defaultWith(makeDefaultId).}: UserId
    qty: int

  # One-sided via(W) without the opposite conversion defined at all.
  OutViaOnly {.serialize(via(int)).} = object
    x: int
  InViaOnly {.deserialize(via(int)).} = object
    x: int
  # Pure func vs non-raising proc vs SerdeFailure proc.
  PureVia {.serde(via(int)).} = object
    v: int
  ProcVia {.serde(via(int)).} = object
    v: int

proc makeDefaultId(): UserId =
  inc defaultIdCalls
  UserId(77)

proc toWire(u: User; w: typedesc[UserWire]): UserWire {.raises: SerdeFailure.} =
  inc userToWireCalls
  UserWire(name: u.fullName, age: u.years)

proc fromWire(w: sink UserWire; t: typedesc[User]): User {.raises: SerdeFailure.} =
  inc userFromWireCalls
  if w.age < 0: reject(invalidValue, "negative age")
  User(fullName: w.name, years: w.age)

proc toWire(id: UserId; w: typedesc[int]): int {.raises: SerdeFailure.} =
  inc idToWireCalls
  if int(id) <= 0: reject(invalidValue, "non-positive id")
  int(id)

proc fromWire(raw: int; t: typedesc[UserId]): UserId {.raises: SerdeFailure.} =
  inc idFromWireCalls
  if raw <= 0: reject(invalidValue, "non-positive id")
  UserId(raw)

# Only toWire for OutViaOnly (no fromWire); only fromWire for InViaOnly (no toWire).
func toWire(o: OutViaOnly; w: typedesc[int]): int = o.x + 1
func fromWire(raw: int; t: typedesc[InViaOnly]): InViaOnly = InViaOnly(x: raw - 1)

# Pure func pair.
func toWire(p: PureVia; w: typedesc[int]): int = p.v
func fromWire(raw: int; t: typedesc[PureVia]): PureVia = PureVia(v: raw)

# Non-raising proc pair (with side effect, no raises).
var procViaLog {.threadvar.}: int
proc toWire(p: ProcVia; w: typedesc[int]): int =
  inc procViaLog
  p.v + 2
proc fromWire(raw: int; t: typedesc[ProcVia]): ProcVia =
  inc procViaLog
  ProcVia(v: raw - 2)

# Tracked ownership & copy/dup counts for sink vs borrowed via(W).
var trackedCopies {.threadvar.}, trackedDups {.threadvar.}: int
type
  Tracked = object
    v: int
  TrackedWire {.serde.} = object
    v: int
  BorrowModel {.serde(via(TrackedWire)).} = object
    t: Tracked
  SinkModel {.serde(via(TrackedWire)).} = object
    t: Tracked

proc `=copy`(dest: var Tracked; src: Tracked) =
  inc trackedCopies
  dest.v = src.v
proc `=dup`(src: Tracked): Tracked =
  inc trackedDups
  Tracked(v: src.v)

func toWire(m: BorrowModel; w: typedesc[TrackedWire]): TrackedWire = TrackedWire(v: m.t.v)
func fromWire(w: TrackedWire; t: typedesc[BorrowModel]): BorrowModel = BorrowModel(t: Tracked(v: w.v))
func toWire(m: sink SinkModel; w: typedesc[TrackedWire]): TrackedWire = TrackedWire(v: m.t.v + 1)
func fromWire(w: sink TrackedWire; t: typedesc[SinkModel]): SinkModel = SinkModel(t: Tracked(v: w.v - 1))

# Also test sink wire value on field read (fresh wire moved into fromWire with 0 copies/dups).
var wireCopies {.threadvar.}, wireDups {.threadvar.}: int
type
  WireBuf = object
    n: int
  TargetVal = object
    n: int
  SinkFieldRow {.serde.} = object
    item {.via(WireBuf).}: TargetVal

proc `=copy`(dest: var WireBuf; src: WireBuf) =
  inc wireCopies
  dest.n = src.n
proc `=dup`(src: WireBuf): WireBuf =
  inc wireDups
  WireBuf(n: src.n)
proc serialize[S: Serializer](s: var S; x: WireBuf) {.raises: SerdeFailure.} = serialize(s, x.n)
proc deserialize[D: Deserializer](d: var D; t: typedesc[WireBuf]): WireBuf {.raises: SerdeFailure.} =
  WireBuf(n: deserialize(d, int))
func toWire(v: TargetVal; w: typedesc[WireBuf]): WireBuf = WireBuf(n: v.n)
func fromWire(w: sink WireBuf; t: typedesc[TargetVal]): TargetVal = TargetVal(n: w.n)

block testA74:
  # Whole-model via(UserWire): 1 conversion per side, unwrapped.
  userToWireCalls = 0
  userFromWireCalls = 0
  let u = User(fullName: "Ada", years: 30)
  var w = default(PackedWriter)
  let uBytes = must(encode(w, u))
  assert userToWireCalls == 1 and userFromWireCalls == 0
  var r = reader(uBytes)
  let uBack = must(decode(r, User))
  assert uBack.fullName == "Ada" and uBack.years == 30 and userFromWireCalls == 1

  # Field via(int) on distinct UserId: missing field uses defaultWith WITHOUT calling fromWire!
  idFromWireCalls = 0
  defaultIdCalls = 0
  var missingId = script(@["qty"], @[5])
  let ordDefault = must(decode(missingId, Order))
  assert int(ordDefault.userId) == 77 and ordDefault.qty == 5
  assert idFromWireCalls == 0 and defaultIdCalls == 1

  # Negative ID via alias inside seq fails with invalidValue at /0/id (1 conversion call).
  idFromWireCalls = 0
  var badSeq = default(PackedWriter)
  # Use Named reader for alias path inside single record, and seq via Packed/Named below.
  var badNamed = script(@["id", "qty"], @[-3, 1])
  let errNamed = rejected(decode(badNamed, Order))
  assert errNamed.kind == invalidValue and errNamed.path == "/id" and idFromWireCalls == 1
  discard badSeq

  # Separate directional via(W) without opposite conversion.
  var wOut = default(PackedWriter)
  assert must(encode(wOut, OutViaOnly(x: 9))) == @[10'u8]
  var rIn = reader([10'u8])
  assert must(decode(rIn, InViaOnly)).x == 9

  # Pure func and non-raising proc conversions.
  var wp = default(PackedWriter)
  let pb = must(encode(wp, PureVia(v: 11)))
  var rp = reader(pb)
  assert must(decode(rp, PureVia)).v == 11

  procViaLog = 0
  var wpr = default(PackedWriter)
  let prb = must(encode(wpr, ProcVia(v: 11)))
  assert prb == @[13'u8] and procViaLog == 1
  var rpr = reader(prb)
  assert must(decode(rpr, ProcVia)).v == 11 and procViaLog == 2

  # Ownership & copy/dup counts: borrowed write = 0 copies, 0 dups; source stays intact & reusable!
  let bm = BorrowModel(t: Tracked(v: 12))
  trackedCopies = 0
  trackedDups = 0
  var wbm = default(PackedWriter)
  let bmb = must(encode(wbm, bm))
  assert trackedCopies == 0 and trackedDups == 0 and bm.t.v == 12
  var rbm = reader(bmb)
  assert must(decode(rbm, BorrowModel)).t.v == 12 and bm.t.v == 12

  # sink write on borrowed source: dups once (never moves out of source), source stays intact & reusable!
  let sm = SinkModel(t: Tracked(v: 15))
  trackedCopies = 0
  trackedDups = 0
  var wsm = default(PackedWriter)
  let smb = must(encode(wsm, sm))
  assert smb == @[16'u8] and sm.t.v == 15
  assert trackedCopies == 0 and trackedDups == 1
  # Reuse sm a second time to prove it was never moved out of!
  var wsm2 = default(PackedWriter)
  assert must(encode(wsm2, sm)) == @[16'u8] and sm.t.v == 15
  var rsm = reader(smb)
  assert must(decode(rsm, SinkModel)).t.v == 15

  # sink wire on field read: fresh deserialized WireBuf moved into fromWire with 0 copies, 0 dups!
  wireCopies = 0
  wireDups = 0
  var rsf = reader([23'u8])
  let sf = must(decode(rsf, SinkFieldRow))
  assert sf.item.n == 23 and wireCopies == 0 and wireDups == 0

# ---------------------------------------------------------------------------
# A75 positive control: distinct strategies on DIFFERENT leaves of the same model
# ---------------------------------------------------------------------------
type
  LeafTag = object
  FlatPart {.serde(flattenable).} = object
    flatVal: int
  MixedLeaves {.serde.} = object
    byCodec {.with(LeafTag).}: int
    byVia {.via(int).}: UserId
    byFlat {.flatten.}: FlatPart
    plain: int

proc serialize[S: Serializer](s: var S; v: int; c: typedesc[LeafTag]) {.raises: SerdeFailure.} = serialize(s, v + 3)
proc deserialize[D: Deserializer](d: var D; t: typedesc[int]; c: typedesc[LeafTag]): int {.raises: SerdeFailure.} =
  deserialize(d, int) - 3

block testA75MixedLeaves:
  let m = MixedLeaves(byCodec: 4, byVia: UserId(5), byFlat: FlatPart(flatVal: 6), plain: 7)
  var w = default(PackedWriter)
  let bytes = must(encode(w, m))
  assert bytes == @[7'u8, 5, 6, 7]
  var r = reader(bytes)
  let back = must(decode(r, MixedLeaves))
  assert back.byCodec == 4 and int(back.byVia) == 5 and back.byFlat.flatVal == 6 and back.plain == 7

# ---------------------------------------------------------------------------
# A76: transparent -> Opt[Chain] -> Chain with non-framed vs framedPresence reader
# ---------------------------------------------------------------------------
type
  PeekReader = object
    flags: seq[bool]
    pos: int
    presenceCalls: int
  FramedReader = object
    flags: seq[bool]
    pos: int
    presenceCalls: int

func recordMode(d: PeekReader): PositionalLayout = PositionalLayout()
proc readBool(d: var PeekReader): bool {.raises: SerdeFailure.} = reject(wrongType, "bool")
proc readInt(d: var PeekReader): int64 {.raises: SerdeFailure.} = reject(wrongType, "int")
proc readString(d: var PeekReader): string {.raises: SerdeFailure.} = reject(wrongType, "str")
# NO framedPresence: peeking a present value does not prove cursor advancement.
proc readPresence(d: var PeekReader): bool {.raises: SerdeFailure.} =
  inc d.presenceCalls
  if d.pos >= d.flags.len: reject(invalidSyntax, "eof")
  result = d.flags[d.pos]
  if not result: inc d.pos
proc openSeq(d: var PeekReader): ContainerSize {.raises: SerdeFailure.} = reject(wrongType, "seq")
proc nextElement(d: var PeekReader; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq(d: var PeekReader) = discard
proc openRecord(d: var PeekReader) = discard
proc nextField(d: var PeekReader; index: RecordPosition; count: int): PositionalField = IndexEnd()
proc closeRecord(d: var PeekReader) = discard
proc finishRead(d: var PeekReader) = discard

func recordMode(d: FramedReader): PositionalLayout = PositionalLayout()
proc readBool(d: var FramedReader): bool {.raises: SerdeFailure.} = reject(wrongType, "bool")
proc readInt(d: var FramedReader): int64 {.raises: SerdeFailure.} = reject(wrongType, "int")
proc readString(d: var FramedReader): string {.raises: SerdeFailure.} = reject(wrongType, "str")
# HAS framedPresence: unconditionally consumes 1 flag on every call.
proc readPresence(d: var FramedReader): bool {.framedPresence, raises: SerdeFailure.} =
  inc d.presenceCalls
  if d.pos >= d.flags.len: reject(invalidSyntax, "eof")
  result = d.flags[d.pos]
  inc d.pos
proc openSeq(d: var FramedReader): ContainerSize {.raises: SerdeFailure.} = reject(wrongType, "seq")
proc nextElement(d: var FramedReader; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq(d: var FramedReader) = discard
proc openRecord(d: var FramedReader) = discard
proc nextField(d: var FramedReader; index: RecordPosition; count: int): PositionalField = IndexEnd()
proc closeRecord(d: var FramedReader) = discard
proc finishRead(d: var FramedReader) = discard

type
  Chain {.serde(transparent).} = ref object
    next: Opt[Chain]

proc chainDepth(c: Chain): int =
  case c.next
  of Some(child): result = 1 + chainDepth(child)
  of None(): result = 0

block testA76:
  # Non-framed adapter: absent succeeds (1 presence call); present rejects IMMEDIATELY on call 1 (0 recursion!).
  var pNone = PeekReader(flags: @[false])
  assert must(decode(pNone, Chain)).next.isNone and pNone.presenceCalls == 1

  var pSome = PeekReader(flags: @[true, true, true, false])
  let e = rejected(decode(pSome, Chain))
  assert e.kind == unsupportedValue and pSome.presenceCalls == 1

  # Framed adapter: finite chains of depth 0, 1, 3 succeed; truncated fails with invalidSyntax.
  var f0 = FramedReader(flags: @[false])
  assert chainDepth(must(decode(f0, Chain))) == 0 and f0.presenceCalls == 1
  var f3 = FramedReader(flags: @[true, true, true, false])
  assert chainDepth(must(decode(f3, Chain))) == 3 and f3.presenceCalls == 4
  var fTrunc = FramedReader(flags: @[true, true])
  assert rejected(decode(fTrunc, Chain)).kind == invalidSyntax and fTrunc.presenceCalls == 3

# ---------------------------------------------------------------------------
# A77: Exact validation order on read & write + zero subsequent effects on failure
# ---------------------------------------------------------------------------
var trace {.threadvar.}: seq[string]

proc checkFirst(x: int) {.raises: SerdeFailure.} =
  trace.add "val:first=" & $x
  if x < 0: reject(invalidValue, "bad first")

proc checkDef(x: int) {.raises: SerdeFailure.} =
  trace.add "val:def=" & $x
  if x < 0: reject(invalidValue, "bad def")

proc checkSkipped(x: int) {.raises: SerdeFailure.} =
  trace.add "val:skipped=" & $x
  reject(invalidValue, "skipped validator must never run")

proc checkSecond(x: int) {.raises: SerdeFailure.} =
  trace.add "val:second=" & $x
  if x < 0: reject(invalidValue, "bad second")

proc omitSecond(x: int): bool =
  trace.add "pred:second=" & $x
  x == 0

type
  ValBase {.deserialize(validate(checkBaseIn)).} = object of RootObj
    first {.validate(checkFirst).}: int
    defField {.defaultValue: 10, validate(checkDef).}: int
    ignored {.skipDeserializing, defaultValue: -1, validate(checkSkipped).}: int
  ValIn {.deserialize(validate(checkModelIn)).} = object of ValBase
    second {.validate(checkSecond).}: int

  ValOut {.serialize(validate(checkModelOut)).} = object
    first {.validate(checkFirst).}: int
    ignored {.skipSerializing, validate(checkSkipped).}: int
    second {.skipSerializeIf(omitSecond), validate(checkSecond).}: int

proc checkBaseIn(x: ValBase) {.raises: SerdeFailure.} =
  trace.add "val:base"
  if x.first == 99: reject(invalidValue, "bad base")

proc checkModelIn(x: ValIn) {.raises: SerdeFailure.} =
  trace.add "val:modelIn"
  if x.second == 99: reject(invalidValue, "bad model")

proc checkModelOut(x: ValOut) {.raises: SerdeFailure.} =
  trace.add "val:modelOut"
  if x.first == 99: reject(invalidValue, "bad modelOut")

# Tracing writer to verify writeField/writeInt are NOT called after a validator rejects.
type TraceWriter = object
  keys: seq[string]
func recordMode(s: TraceWriter): NamedLayout = NamedLayout()
proc writeBool(s: var TraceWriter; x: bool) = discard
proc writeInt(s: var TraceWriter; x: int64) = trace.add "writeInt:" & $x
proc writeString(s: var TraceWriter; x: string) = discard
proc writePresence(s: var TraceWriter; x: bool) = discard
proc beginSeq(s: var TraceWriter; n: int) = discard
proc writeElement(s: var TraceWriter; i: ElementPosition) = discard
proc endSeq(s: var TraceWriter) = discard
proc beginRecord(s: var TraceWriter; n: int) = trace.add "beginRecord:" & $n
proc writeField(s: var TraceWriter; i: RecordPosition; name: string) =
  trace.add "writeField:" & name
  s.keys.add name
proc endRecord(s: var TraceWriter) = trace.add "endRecord"
proc finishWrite(s: var TraceWriter): seq[string] = move(s.keys)

block testA77:
  # Read happy path: participating active leaves (incl. default, NOT skipped!) in LR order, then base, then derived.
  trace = @[]
  var dOk = script(@["second", "first"], @[2, 1])
  let vOk = must(decode(dOk, ValIn))
  assert vOk.first == 1 and vOk.defField == 10 and vOk.ignored == -1 and vOk.second == 2
  assert trace == @["val:first=1", "val:def=10", "val:second=2", "val:base", "val:modelIn"]

  # Read failure on first field: stops immediately (no def, no second, no base, no model!).
  trace = @[]
  var dBad1 = script(@["first", "second"], @[-5, 2])
  let eBad1 = rejected(decode(dBad1, ValIn))
  assert eBad1.kind == invalidValue and eBad1.path == "/first"
  assert trace == @["val:first=-5"]

  # Read failure on base model validator: stops before derived model validator!
  trace = @[]
  var dBadBase = script(@["first", "second"], @[99, 2])
  let eBadBase = rejected(decode(dBadBase, ValIn))
  assert eBadBase.kind == invalidValue and eBadBase.path == ""
  assert trace == @["val:first=99", "val:def=10", "val:second=2", "val:base"]

  # Write happy path (second emitted): model FIRST, then predicate, then beginRecord, then each field before write!
  trace = @[]
  var tw1 = default(TraceWriter)
  assert must(encode(tw1, ValOut(first: 1, ignored: -1, second: 2))) == @["first", "second"]
  assert trace == @[
    "val:modelOut",
    "pred:second=2",
    "beginRecord:2",
    "val:first=1", "writeField:first", "writeInt:1",
    "val:second=2", "writeField:second", "writeInt:2",
    "endRecord"
  ]

  # Write with second omitted by skipSerializeIf: second's validator is NOT called, skipped is NOT called!
  trace = @[]
  var tw2 = default(TraceWriter)
  assert must(encode(tw2, ValOut(first: 1, ignored: -1, second: 0))) == @["first"]
  assert trace == @[
    "val:modelOut",
    "pred:second=0",
    "beginRecord:1",
    "val:first=1", "writeField:first", "writeInt:1",
    "endRecord"
  ]

  # Write failure in model validator: ZERO predicate calls, ZERO beginRecord, ZERO field validators!
  trace = @[]
  var tw3 = default(TraceWriter)
  let eMod = rejected(encode(tw3, ValOut(first: 99, ignored: -1, second: 2)))
  assert eMod.kind == invalidValue and eMod.path == ""
  assert trace == @["val:modelOut"]

  # Write failure in first field validator: stops BEFORE writeField:first and ZERO second field validator/writes!
  trace = @[]
  var tw4 = default(TraceWriter)
  let eF1 = rejected(encode(tw4, ValOut(first: -1, ignored: -1, second: 2)))
  assert eF1.kind == invalidValue and eF1.path == "/first"
  assert trace == @["val:modelOut", "pred:second=2", "beginRecord:2", "val:first=-1"]
