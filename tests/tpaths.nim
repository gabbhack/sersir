## Path computation from SchemaPlan and actual received spelling
## (S05: A16, A17, A64, A112).
{.feature: "assumeSync".}
import checkcalls
import std/[assertions, opt]
import sersir, sersir/keys
import sersir/plugin/markers
from packed import PackedWriter, reader

# ---------------------------------------------------------------------------
# Minimal tree-capable named reader supporting nested records, sequences,
# null/int/bool/string values, and cursor advancement to prove saved spellings
# survive moving the cursor to subsequent keys (A16, A17, A64, A112).
# ---------------------------------------------------------------------------
type
  NodeKind = enum
    nkInt, nkBool, nkStr, nkSeq, nkRec
  Node = ref object
    case kind: NodeKind
    of nkInt: i: int64
    of nkBool: b: bool
    of nkStr: s: string
    of nkSeq: elems: seq[Node]
    of nkRec:
      keys: seq[string]
      vals: seq[Node]

  Frame = object
    node: Node
    pos: int

  TreeReader = object
    root: Node
    stack: seq[Frame]
    hasPending: bool
    pending: Node

  PlannedTreeReader = object
    inner: TreeReader

func nInt(v: int64): Node = Node(kind: nkInt, i: v)
func nBool(v: bool): Node = Node(kind: nkBool, b: v)
func nStr(v: string): Node = Node(kind: nkStr, s: v)
func nSeq(xs: sink seq[Node]): Node = Node(kind: nkSeq, elems: xs)
func nRec(ks: sink seq[string]; vs: sink seq[Node]): Node = Node(kind: nkRec, keys: ks, vals: vs)

proc initTree(n: Node): TreeReader = TreeReader(root: n, stack: @[], hasPending: true, pending: n)
proc initPlannedTree(n: Node): PlannedTreeReader = PlannedTreeReader(inner: initTree(n))

proc takeNode(r: var TreeReader): Node {.raises: SerdeFailure.} =
  if not r.hasPending: reject(invalidSyntax, "unexpected end")
  result = r.pending
  r.hasPending = false

func recordMode*(r: TreeReader): NamedLayout = NamedLayout()
proc readBool*(r: var TreeReader): bool {.raises: SerdeFailure.} =
  let n = r.takeNode()
  if n.kind != nkBool: reject(wrongType, "expected bool")
  result = n.b
proc readInt*(r: var TreeReader): int64 {.raises: SerdeFailure.} =
  let n = r.takeNode()
  if n.kind != nkInt: reject(wrongType, "expected int")
  result = n.i
proc readString*(r: var TreeReader): string {.raises: SerdeFailure.} =
  let n = r.takeNode()
  if n.kind != nkStr: reject(wrongType, "expected string")
  result = n.s
proc readPresence*(r: var TreeReader): bool {.raises: SerdeFailure.} = true
proc openSeq*(r: var TreeReader): ContainerSize {.raises: SerdeFailure.} =
  let n = r.takeNode()
  if n.kind != nkSeq: reject(wrongType, "expected seq")
  r.stack.add Frame(node: n, pos: 0)
  result = ExactCount(length: n.elems.len)
proc nextElement*(r: var TreeReader; index: ElementPosition; count: ContainerSize): bool =
  let top = r.stack.high
  let f = r.stack[top]
  if f.pos >= f.node.elems.len: return false
  r.pending = f.node.elems[f.pos]
  r.hasPending = true
  inc r.stack[top].pos
  result = true
proc closeSeq*(r: var TreeReader) = discard r.stack.pop()
proc openRecord*(r: var TreeReader) {.raises: SerdeFailure.} =
  let n = r.takeNode()
  if n.kind != nkRec: reject(wrongType, "expected record")
  r.stack.add Frame(node: n, pos: 0)
proc nextField*(r: var TreeReader; index: RecordPosition; count: int): NamedField =
  let top = r.stack.high
  let f = r.stack[top]
  if f.pos >= f.node.keys.len: return NameEnd()
  let k = f.node.keys[f.pos]
  if f.pos < f.node.vals.len:
    r.pending = f.node.vals[f.pos]
    r.hasPending = true
  else:
    r.hasPending = false
  inc r.stack[top].pos
  result = ByName(name: k)
proc closeRecord*(r: var TreeReader) = discard r.stack.pop()
proc skipValue*(r: var TreeReader) {.raises: SerdeFailure.} = discard r.takeNode()
proc finishRead*(r: var TreeReader) = discard

func recordMode*(r: PlannedTreeReader): NamedLayout = NamedLayout()
proc readBool*(r: var PlannedTreeReader): bool {.raises: SerdeFailure.} = r.inner.readBool()
proc readInt*(r: var PlannedTreeReader): int64 {.raises: SerdeFailure.} = r.inner.readInt()
proc readString*(r: var PlannedTreeReader): string {.raises: SerdeFailure.} = r.inner.readString()
proc readPresence*(r: var PlannedTreeReader): bool {.raises: SerdeFailure.} = r.inner.readPresence()
proc openSeq*(r: var PlannedTreeReader): ContainerSize {.raises: SerdeFailure.} = r.inner.openSeq()
proc nextElement*(r: var PlannedTreeReader; index: ElementPosition; count: ContainerSize): bool =
  r.inner.nextElement(index, count)
proc closeSeq*(r: var PlannedTreeReader) = r.inner.closeSeq()
proc openRecord*(r: var PlannedTreeReader) {.raises: SerdeFailure.} = r.inner.openRecord()
proc nextField*(r: var PlannedTreeReader; index: RecordPosition; count: int): NamedField =
  r.inner.nextField(index, count)
proc closeRecord*(r: var PlannedTreeReader) = r.inner.closeRecord()
proc skipValue*(r: var PlannedTreeReader) {.raises: SerdeFailure.} = r.inner.skipValue()
proc finishRead*(r: var PlannedTreeReader) = r.inner.finishRead()
proc nextMatchedField*(r: var PlannedTreeReader; index: RecordPosition; names: openArray[string];
    expected: SpellingHint; plan: openArray[KeyPlanEntry]; canSkip: bool): MatchedField {.raises: SerdeFailure.} =
  case r.inner.nextField(index, names.len)
  of NameEnd(): return MatchEnd()
  of ByName(key):
    let m = matchKey(key.toOpenArray(), names, plan)
    if m.found: return MatchHit(spelling: m.id)
    if canSkip:
      atPath(key): r.inner.skipValue()
      return MatchSkipped()
    result = MatchUnknown(name: key)

template decodeTreeWith(d, T, hints: untyped): untyped {.untyped.} =
  block:
    proc run(r: var TreeReader): T {.raises: SerdeFailure.} =
      ssReadBodyWith((T, ), "", hints, CodecSite[T], (r, result), (TreeReader, ))
      r.finishRead()
    run(d)

# ---------------------------------------------------------------------------
# A16: default factory and directional predicate throwing in "a/b~" inside "inner"
# -> /inner/a~1b~0, exactly 1 call each.
# ---------------------------------------------------------------------------
var defCalls = 0
proc failDefault(): int {.raises: SerdeFailure.} =
  inc defCalls
  reject(invalidValue, "default failed")

var predCalls = 0
proc failPred(x: int): bool {.raises: SerdeFailure.} =
  inc predCalls
  reject(invalidValue, "predicate failed")

type
  InnerDef {.serde.} = object
    val {.renamed("a/b~"), defaultWith(failDefault).}: int
  OuterDef {.serde.} = object
    inner: InnerDef

  InnerPred {.serialize.} = object
    val {.renamed("a/b~"), skipSerializeIf(failPred).}: int
  OuterPred {.serialize.} = object
    inner: InnerPred

  PlainKeyWriter = object
    keys: seq[string]

func recordMode*(w: PlainKeyWriter): NamedLayout = NamedLayout()
proc writeBool*(w: var PlainKeyWriter; v: bool) = discard
proc writeInt*(w: var PlainKeyWriter; v: int64) = discard
proc writeString*(w: var PlainKeyWriter; v: string) = discard
proc writePresence*(w: var PlainKeyWriter; present: bool) = discard
proc beginSeq*(w: var PlainKeyWriter; count: int) = discard
proc writeElement*(w: var PlainKeyWriter; index: ElementPosition) = discard
proc endSeq*(w: var PlainKeyWriter) = discard
proc beginRecord*(w: var PlainKeyWriter; count: int) = discard
proc writeField*(w: var PlainKeyWriter; index: RecordPosition; name: string) = w.keys.add name
proc endRecord*(w: var PlainKeyWriter) = discard
proc finishWrite*(w: var PlainKeyWriter): seq[string] = w.keys

proc testA16() =
  for hints in ["linear,direct", "switch,direct", "switch,batch,ungrouped", "switch,batch,grouped"]:
    defCalls = 0
    var d = initTree(nRec(@["inner"], @[nRec(@[], @[])]))
    let e =
      case hints
      of "linear,direct": rejected(decodeTreeWith(d, OuterDef, "linear,direct"))
      of "switch,direct": rejected(decodeTreeWith(d, OuterDef, "switch,direct"))
      of "switch,batch,ungrouped": rejected(decodeTreeWith(d, OuterDef, "switch,batch,ungrouped"))
      else: rejected(decodeTreeWith(d, OuterDef, "switch,batch,grouped"))
    assert e.kind == invalidValue and e.path == "/inner/a~1b~0" and defCalls == 1

  predCalls = 0
  var w = PlainKeyWriter()
  let ew = rejected(encode(w, OuterPred(inner: InnerPred(val: 7))))
  assert ew.kind == invalidValue and ew.path == "/inner/a~1b~0" and predCalls == 1

# ---------------------------------------------------------------------------
# A17: user_id then old/a~ (and reverse) -> duplicateField on second actual
# spelling, before reading the second value.
# ---------------------------------------------------------------------------
type
  AliasRow {.serde(renameAll(SnakeCase)).} = object
    userId {.aliases("old/a~").}: int

template checkDupOrders(hints: untyped) {.untyped.} =
  block:
    var d1 = initTree(nRec(@["user_id", "old/a~"], @[nInt(1)]))
    let e1 = rejected(decodeTreeWith(d1, AliasRow, hints))
    assert e1.kind == duplicateField and e1.path == "/old~1a~0"

    var d2 = initTree(nRec(@["old/a~", "user_id"], @[nInt(1)]))
    let e2 = rejected(decodeTreeWith(d2, AliasRow, hints))
    assert e2.kind == duplicateField and e2.path == "/user_id"

proc testA17() =
  checkDupOrders("linear,direct")
  checkDupOrders("switch,direct")
  checkDupOrders("switch,batch,ungrouped")
  checkDupOrders("switch,batch,grouped")

  # Also verify PlannedFields (nextPlannedField) path on both orders.
  var p1 = initPlannedTree(nRec(@["user_id", "old/a~"], @[nInt(1)]))
  let ep1 = rejected(decode(p1, AliasRow))
  assert ep1.kind == duplicateField and ep1.path == "/old~1a~0"

  var p2 = initPlannedTree(nRec(@["old/a~", "user_id"], @[nInt(1)]))
  let ep2 = rejected(decode(p2, AliasRow))
  assert ep2.kind == duplicateField and ep2.path == "/user_id"

# ---------------------------------------------------------------------------
# A64: skipped + aliases("old/a~") + failing factory, NO validator.
# Key supplied -> /old~1a~0; key absent -> /n; 1 call across ALL strategies.
# ---------------------------------------------------------------------------
var skippedCalls = 0
proc failSkipped(): int {.raises: SerdeFailure.} =
  inc skippedCalls
  reject(invalidValue, "skipped factory failed")

type
  SkippedSmall {.serde.} = object
    n {.skipped, aliases("old/a~"), defaultWith(failSkipped).}: int
    ok: int

  SkippedWide {.serde.} = object
    n {.skipped, aliases("old/a~"), defaultWith(failSkipped).}: int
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
    ok {.defaultValue: 0.}: int

template checkA64(T: untyped; hints: untyped) {.untyped.} =
  block:
    # Supplied via alias (and cursor moves on to "ok" after skipping "old/a~")
    skippedCalls = 0
    var dSup = initTree(nRec(@["old/a~", "ok"], @[nInt(5), nInt(1)]))
    let eSup = rejected(decodeTreeWith(dSup, T, hints))
    assert eSup.kind == invalidValue and eSup.path == "/old~1a~0" and skippedCalls == 1

    # Absent -> canonical "/n"
    skippedCalls = 0
    var dAbs = initTree(nRec(@["ok"], @[nInt(1)]))
    let eAbs = rejected(decodeTreeWith(dAbs, T, hints))
    assert eAbs.kind == invalidValue and eAbs.path == "/n" and skippedCalls == 1

proc testA64() =
  checkA64(SkippedSmall, "linear,direct")
  checkA64(SkippedSmall, "switch,direct")
  checkA64(SkippedSmall, "switch,batch,ungrouped")
  checkA64(SkippedSmall, "switch,batch,grouped")
  checkA64(SkippedWide, "linear,direct")
  checkA64(SkippedWide, "switch,batch,ungrouped")
  checkA64(SkippedWide, "switch,batch,grouped")

  # Also check via PlannedFields reader
  skippedCalls = 0
  var ps = initPlannedTree(nRec(@["old/a~", "ok"], @[nInt(5), nInt(1)]))
  let eps = rejected(decode(ps, SkippedSmall))
  assert eps.kind == invalidValue and eps.path == "/old~1a~0" and skippedCalls == 1

# ---------------------------------------------------------------------------
# A112: root "", empty key "/", single escaping (~ -> ~0, / -> ~1, ~1 -> ~01),
# UTF-8 in nested array, flattened field without container segment + preserved
# spelling after cursor moves, explicit tag, positional canonical leaf.
# ---------------------------------------------------------------------------
proc rejectRoot(r: RootValidated) {.raises: SerdeFailure.} =
  reject(invalidValue, "bad root")

proc rejectLeaf(v: int) {.raises: SerdeFailure.} =
  reject(invalidValue, "bad leaf")

type
  RootValidated {.serde(validate(rejectRoot)).} = object
    id: int

  StrictEmpty {.serde(denyUnknownFields).} = object
    id: int

  SpecialItem {.serde.} = object
    emptyKey {.renamed("").}: int
    tildeOne {.renamed("~1").}: int
    utf8Key {.renamed("ключ/λ~я").}: int

  SpecialArray {.serde.} = object
    items: seq[SpecialItem]

  FlatPart {.serde(flattenable).} = object
    code {.renamed("p/q~"), aliases("alt/z~"), validate(rejectLeaf).}: int

  FlatOuter {.serde.} = object
    part {.flatten.}: FlatPart
    tail: int

  TaggedRecord {.serde.} = object
    case kind {.renamed("t/k~").}: bool
    of true: v: int
    of false: discard

  PosLeaf {.serde(renameAll(SnakeCase)).} = object
    firstField {.renamed("pos/a~").}: int
    secondField: int

proc testA112() =
  # Root errors -> path == ""
  var dRootType = initTree(nStr("not-int"))
  let eRootType = rejected(decode(dRootType, int))
  assert eRootType.kind == wrongType and eRootType.path == ""

  var dRootVal = initTree(nRec(@["id"], @[nInt(1)]))
  let eRootVal = rejected(decode(dRootVal, RootValidated))
  assert eRootVal.kind == invalidValue and eRootVal.path == ""

  # Empty key -> path == "/"
  var dEmptyUnk = initTree(nRec(@[""], @[nInt(1)]))
  let eEmptyUnk = rejected(decode(dEmptyUnk, StrictEmpty))
  assert eEmptyUnk.kind == unknownField and eEmptyUnk.path == "/"

  # Empty key, ~1 (escaped once -> ~01), and UTF-8 / ~ inside nested array
  let ks = @["", "~1", "ключ/λ~я"]
  let goodItem = nRec(ks, @[nInt(1), nInt(2), nInt(3)])
  let badEmpty = nRec(ks, @[nStr("bad"), nInt(2), nInt(3)])
  var dArrEmpty = initTree(nRec(@["items"], @[nSeq(@[goodItem, badEmpty])]))
  let eArrEmpty = rejected(decode(dArrEmpty, SpecialArray))
  assert eArrEmpty.kind == wrongType and eArrEmpty.path == "/items/1/"

  let badTilde = nRec(ks, @[nInt(1), nStr("bad"), nInt(3)])
  var dArrTilde = initTree(nRec(@["items"], @[nSeq(@[goodItem, goodItem, badTilde])]))
  let eArrTilde = rejected(decode(dArrTilde, SpecialArray))
  assert eArrTilde.kind == wrongType and eArrTilde.path == "/items/2/~01"

  let badUtf8 = nRec(ks, @[nInt(1), nInt(2), nStr("bad")])
  var dArrUtf8 = initTree(nRec(@["items"], @[nSeq(@[goodItem, goodItem, badUtf8])]))
  let eArrUtf8 = rejected(decode(dArrUtf8, SpecialArray))
  assert eArrUtf8.kind == wrongType and eArrUtf8.path == "/items/2/ключ~1λ~0я"

  # Flattened field: no /part segment, and received alias preserved AFTER cursor moves to "tail"
  var dFlatMiss = initTree(nRec(@["tail"], @[nInt(9)]))
  let eFlatMiss = rejected(decode(dFlatMiss, FlatOuter))
  assert eFlatMiss.kind == missingField and eFlatMiss.path == "/p~1q~0"

  var dFlatMoved = initTree(nRec(@["alt/z~", "tail"], @[nInt(5), nInt(9)]))
  let eFlatMoved = rejected(decode(dFlatMoved, FlatOuter))
  assert eFlatMoved.kind == invalidValue and eFlatMoved.path == "/alt~1z~0"

  # Explicit tag: named missing & positional truncated
  var dTagMiss = initTree(nRec(@[], @[]))
  let eTagMiss = rejected(decode(dTagMiss, TaggedRecord))
  assert eTagMiss.kind == missingField and eTagMiss.path == "/t~1k~0"

  var dTagPos = reader([])
  let eTagPos = rejected(decode(dTagPos, TaggedRecord))
  assert eTagPos.kind == invalidSyntax and eTagPos.path == "/t~1k~0"

  # Positional leaf uses canonical segment (escaped once) on both read & write
  var dPos0 = reader([])
  let ePos0 = rejected(decode(dPos0, PosLeaf))
  assert ePos0.kind == invalidSyntax and ePos0.path == "/pos~1a~0"

  var dPos1 = reader([1'u8])
  let ePos1 = rejected(decode(dPos1, PosLeaf))
  assert ePos1.kind == invalidSyntax and ePos1.path == "/second_field"

  var wPos = PackedWriter()
  let ePosWrite = rejected(encode(wPos, PosLeaf(firstField: 1, secondField: 300)))
  assert ePosWrite.kind == outOfRange and ePosWrite.path == "/second_field"

var convInCalls = 0
var convOutCalls = 0

type
  WrapTrans {.serde(via(int)).} = object
    inner: int

  ConvOuter {.serde.} = object
    item {.renamed("a/b~").}: WrapTrans

proc fromWire(x: int; t: typedesc[WrapTrans]): WrapTrans {.raises: SerdeFailure.} =
  inc convInCalls
  reject(invalidValue, "from failed")

proc toWire(x: WrapTrans; w: typedesc[int]): int {.raises: SerdeFailure.} =
  inc convOutCalls
  reject(invalidValue, "into failed")

proc testConvAndTransparentPath() =
  convInCalls = 0
  var d = initTree(nRec(@["a/b~"], @[nInt(5)]))
  let er = rejected(decode(d, ConvOuter))
  assert er.kind == invalidValue and er.path == "/a~1b~0" and convInCalls == 1

  convOutCalls = 0
  var w = PlainKeyWriter()
  let ew = rejected(encode(w, ConvOuter(item: WrapTrans(inner: 5))))
  assert ew.kind == invalidValue and ew.path == "/a~1b~0" and convOutCalls == 1

testA16()
testA17()
testA64()
testA112()
testConvAndTransparentPath()
