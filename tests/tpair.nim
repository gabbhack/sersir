## Local PAIR validation, one-way adapters, manual overload non-certification,
## and directional projections (S09: A01, A02, A03, A04, A51, A52, A53).
{.feature: "assumeSync".}
import checkcalls
import std/[assertions, opt]
import sersir, named, packed

# ---------------------------------------------------------------------------
# Minimal one-way adapters (A03, A53):
#   WriteOnly satisfies Serializer + Encoder, NEVER Deserializer.
#   ReadOnly satisfies Deserializer + Decoder, NEVER Serializer.
# ---------------------------------------------------------------------------
type
  WriteOnly = object
    keys: seq[string]
    ints: seq[int64]
    strs: seq[string]
  ReadOnly = object
    keys: seq[string]
    ints: seq[int64]
    strs: seq[string]
    pos: int
    intPos: int
    strPos: int

func recordMode*(w: WriteOnly): NamedLayout = NamedLayout()
proc writeBool*(w: var WriteOnly; v: bool) = w.ints.add ord(v)
proc writeInt*(w: var WriteOnly; v: int64) = w.ints.add v
proc writeString*(w: var WriteOnly; v: string) = w.strs.add v
proc writePresence*(w: var WriteOnly; present: bool) = w.ints.add ord(present)
proc beginSeq*(w: var WriteOnly; count: int) = discard
proc writeElement*(w: var WriteOnly; index: ElementPosition) = discard
proc endSeq*(w: var WriteOnly) = discard
proc beginRecord*(w: var WriteOnly; count: int) = discard
proc writeField*(w: var WriteOnly; index: RecordPosition; name: string) = w.keys.add name
proc endRecord*(w: var WriteOnly) = discard
proc finishWrite*(w: var WriteOnly): seq[string] = result = w.keys

func recordMode*(r: ReadOnly): NamedLayout = NamedLayout()
proc readBool*(r: var ReadOnly): bool {.raises: SerdeFailure.} =
  if r.intPos >= r.ints.len: reject(wrongType, "expected bool")
  result = r.ints[r.intPos] != 0
  inc r.intPos
proc readInt*(r: var ReadOnly): int64 {.raises: SerdeFailure.} =
  if r.intPos >= r.ints.len: reject(wrongType, "expected int")
  result = r.ints[r.intPos]
  inc r.intPos
proc readString*(r: var ReadOnly): string {.raises: SerdeFailure.} =
  if r.strPos >= r.strs.len: reject(wrongType, "expected string")
  result = r.strs[r.strPos]
  inc r.strPos
proc readPresence*(r: var ReadOnly): bool {.raises: SerdeFailure.} = r.readBool()
proc openSeq*(r: var ReadOnly): ContainerSize = ExactCount(length: r.ints.len - r.intPos)
proc nextElement*(r: var ReadOnly; index: ElementPosition; count: ContainerSize): bool = r.intPos < r.ints.len
proc closeSeq*(r: var ReadOnly) = discard
proc openRecord*(r: var ReadOnly) = discard
proc nextField*(r: var ReadOnly; index: RecordPosition; count: int): NamedField =
  if r.pos >= r.keys.len: return NameEnd()
  result = ByName(name: r.keys[r.pos])
  inc r.pos
proc closeRecord*(r: var ReadOnly) = discard
proc skipValue*(r: var ReadOnly) =
  if r.intPos < r.ints.len: inc r.intPos
proc finishRead*(r: var ReadOnly) = discard

when WriteOnly is Deserializer:
  {.error: "WriteOnly must not implement Deserializer".}
when ReadOnly is Serializer:
  {.error: "ReadOnly must not implement Serializer".}

# ---------------------------------------------------------------------------
# A01 positive controls: directional projections + symmetric paired model
# ---------------------------------------------------------------------------
func isZero(x: int): bool = x == 0

type
  DirOut {.serialize(skipPrivateSerializing).} = object
    id* {.renameSerialize("user_id").}: int
    opt* {.skipSerializeIf(isZero).}: int
    drop* {.skipSerializing.}: int
    secret: int
  DirIn {.deserialize(skipPrivateDeserializing).} = object
    id* {.renameDeserialize("user_id").}: int
    opt* {.defaultValue: 7.}: int
    drop* {.skipDeserializing, defaultValue: 9.}: int
    secret: int
  PairedModel {.serde(renameAll(SnakeCase)).} = object
    userId* {.aliases("uid", SnakeCase).}: int
    tag* {.defaultValue: "none".}: string
    cache* {.skipped, defaultValue: 42.}: int

proc testA01() =
  var kw = KeyWriter()
  assert must(encode(kw, DirOut(id: 1, opt: 0, drop: 5, secret: 9))) == @["user_id"]
  var kw2 = KeyWriter()
  assert must(encode(kw2, DirOut(id: 1, opt: 2, drop: 5, secret: 9))) == @["user_id", "opt"]
  var din = script(@["user_id"], @[11])
  let rin = must(decode(din, DirIn))
  assert rin.id == 11 and rin.opt == 7 and rin.drop == 9 and rin.secret == 0

  var pw = KeyWriter()
  assert must(encode(pw, PairedModel(userId: 3, tag: "ok", cache: 99))) == @["user_id", "tag"]
  var pin = script(@["uid"], @[3], @[])
  let p = must(decode(pin, PairedModel))
  assert p.userId == 3 and p.tag == "none" and p.cache == 42

# ---------------------------------------------------------------------------
# A02 positive controls: transparent paired (shared field) & directional
# ---------------------------------------------------------------------------
type
  SharedWrap {.serde(transparent).} = object
    value: int
    memo {.skipped, defaultValue: 5.}: int
  WriteWrap {.serialize(transparent).} = object
    outVal: int
    inVal {.skipSerializing.}: int
  ReadWrap {.deserialize(transparent).} = object
    outVal {.skipDeserializing, defaultValue: 1.}: int
    inVal: int

proc testA02() =
  var w = PackedWriter()
  assert must(encode(w, SharedWrap(value: 17, memo: 99))) == @[17'u8]
  var r = reader([17'u8])
  let got = must(decode(r, SharedWrap))
  assert got.value == 17 and got.memo == 5
  var w2 = PackedWriter()
  assert must(encode(w2, WriteWrap(outVal: 8, inVal: 9))) == @[8'u8]
  var r2 = reader([12'u8])
  let got2 = must(decode(r2, ReadWrap))
  assert got2.outVal == 1 and got2.inVal == 12

# ---------------------------------------------------------------------------
# A03 positive controls: paired model on WriteOnly and ReadOnly separately
# ---------------------------------------------------------------------------
proc testA03() =
  var wo = WriteOnly()
  let keys = must(encode(wo, PairedModel(userId: 10, tag: "hi", cache: 3)))
  assert keys == @["user_id", "tag"] and wo.ints == @[10'i64] and wo.strs == @["hi"]

  var ro = ReadOnly(keys: @["uid", "tag"], ints: @[10'i64], strs: @["hi"])
  let m = must(decode(ro, PairedModel))
  assert m.userId == 10 and m.tag == "hi" and m.cache == 42

# ---------------------------------------------------------------------------
# A04 positive controls: consistent paired conversion + independent directional
# ---------------------------------------------------------------------------
type
  Code {.serde(via(int)).} = object
    val: int
  InOnlyCode {.deserialize(via(int)).} = object
    val: int
  OutOnlyCode {.serialize(via(string)).} = object
    val: int

func fromWire(x: int; t: typedesc[Code]): Code = Code(val: x + 1)
func toWire(c: Code; w: typedesc[int]): int = c.val - 1
func fromWire(x: int; t: typedesc[InOnlyCode]): InOnlyCode = InOnlyCode(val: x + 10)
func toWire(c: OutOnlyCode; w: typedesc[string]): string = "v" & $c.val

proc testA04() =
  var w = PackedWriter()
  assert must(encode(w, Code(val: 6))) == @[5'u8]
  var r = reader([5'u8])
  assert must(decode(r, Code)).val == 6

  var rin = reader([4'u8])
  assert must(decode(rin, InOnlyCode)).val == 14
  var wo = WriteOnly()
  discard must(encode(wo, OutOnlyCode(val: 9)))
  assert wo.strs == @["v9"]

# ---------------------------------------------------------------------------
# A51 positive controls: directional parent with one-sided child, and paired
# parent overriding one-sided child via explicit deserWith(C)
# ---------------------------------------------------------------------------
type
  ChildReadOnly {.deserialize(flattenable).} = object
    n: int
  ParentReadOnly {.deserialize.} = object
    child: ChildReadOnly
    items: seq[ChildReadOnly]
    maybe: Opt[ChildReadOnly]
  FlatReadOnly {.deserialize.} = object
    part {.flatten.}: ChildReadOnly
  ChildCodec = object
  ParentOverride {.serde.} = object
    child {.with(ChildCodec).}: ChildReadOnly

proc serialize*[S: Serializer](s: var S; v: ChildReadOnly; c: typedesc[ChildCodec]) {.raises: SerdeFailure.} =
  serialize(s, v.n)
proc deserialize*[D: Deserializer](d: var D; t: typedesc[ChildReadOnly]; c: typedesc[
    ChildCodec]): ChildReadOnly {.raises: SerdeFailure.} =
  ChildReadOnly(n: deserialize(d, int))

proc testA51() =
  var r = reader([7'u8, 2, 1, 2, 1, 9])
  let p = must(decode(r, ParentReadOnly))
  assert p.child.n == 7 and p.items.len == 2 and p.items[1].n == 2 and p.maybe.get(ChildReadOnly()).n == 9
  var rf = reader([4'u8])
  assert must(decode(rf, FlatReadOnly)).part.n == 4

  var w = PackedWriter()
  let bytes = must(encode(w, ParentOverride(child: ChildReadOnly(n: 21))))
  assert bytes == @[21'u8]
  var ro = reader(bytes)
  assert must(decode(ro, ParentOverride)).child.n == 21

# ---------------------------------------------------------------------------
# A52: manual overload non-certification counterexample + deserWith fix
# ---------------------------------------------------------------------------
var manualWriteCalls: int
var manualReadCalls: int
var agreedWriteCalls: int
var agreedReadCalls: int

type
  ScalarWriteChild {.serde.} = object
    id: int
  ParentScalarWrite {.serde.} = object
    child: ScalarWriteChild

  ScalarReadChild {.serde.} = object
    id: int
  ParentScalarRead {.serde.} = object
    child: ScalarReadChild

  AgreedCodec = object
  ParentAgreed {.serde.} = object
    child {.with(AgreedCodec).}: ScalarWriteChild

# Manual write overload emits scalar int instead of a record.
proc serialize*[S: Serializer](s: var S; c: ScalarWriteChild) {.raises: SerdeFailure.} =
  inc manualWriteCalls
  serialize(s, c.id)

# Mirror: manual read overload expects a string while writer emits a record.
proc deserialize*[D: Deserializer](d: var D; t: typedesc[ScalarReadChild]): ScalarReadChild {.raises: SerdeFailure.} =
  inc manualReadCalls
  let s = deserialize(d, string)
  ScalarReadChild(id: s.len)

# Agreed codec fixes both directions explicitly.
proc serialize*[S: Serializer](s: var S; v: ScalarWriteChild; c: typedesc[AgreedCodec]) {.raises: SerdeFailure.} =
  inc agreedWriteCalls
  serialize(s, v.id + 100)
proc deserialize*[D: Deserializer](d: var D; t: typedesc[ScalarWriteChild]; c: typedesc[
    AgreedCodec]): ScalarWriteChild {.raises: SerdeFailure.} =
  inc agreedReadCalls
  ScalarWriteChild(id: deserialize(d, int) - 100)

# Minimal adapter that distinguishes scalar ints from nested records so
# decoding a scalar where a record is expected fails with wrongType.
type
  KindToken = enum
    kInt, kRecStart, kRecEnd
  TypedReader = object
    tokens: seq[KindToken]
    keys: seq[string]
    ints: seq[int64]
    tpos, kpos, ipos: int

func recordMode*(r: TypedReader): NamedLayout = NamedLayout()
proc readBool*(r: var TypedReader): bool {.raises: SerdeFailure.} = reject(wrongType, "expected bool")
proc readInt*(r: var TypedReader): int64 {.raises: SerdeFailure.} =
  if r.tpos >= r.tokens.len or r.tokens[r.tpos] != kInt: reject(wrongType, "expected int")
  inc r.tpos
  result = r.ints[r.ipos]
  inc r.ipos
proc readString*(r: var TypedReader): string {.raises: SerdeFailure.} = reject(wrongType, "expected string")
proc readPresence*(r: var TypedReader): bool {.raises: SerdeFailure.} = reject(wrongType, "expected presence")
proc openSeq*(r: var TypedReader): ContainerSize {.raises: SerdeFailure.} = reject(wrongType, "expected seq")
proc nextElement*(r: var TypedReader; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq*(r: var TypedReader) = discard
proc openRecord*(r: var TypedReader) {.raises: SerdeFailure.} =
  if r.tpos >= r.tokens.len or r.tokens[r.tpos] != kRecStart: reject(wrongType, "expected record")
  inc r.tpos
proc nextField*(r: var TypedReader; index: RecordPosition; count: int): NamedField =
  if r.tpos < r.tokens.len and r.tokens[r.tpos] == kRecEnd: return NameEnd()
  if r.kpos >= r.keys.len: return NameEnd()
  result = ByName(name: r.keys[r.kpos])
  inc r.kpos
proc closeRecord*(r: var TypedReader) {.raises: SerdeFailure.} =
  if r.tpos >= r.tokens.len or r.tokens[r.tpos] != kRecEnd: reject(wrongType, "expected record end")
  inc r.tpos
proc skipValue*(r: var TypedReader) = discard
proc finishRead*(r: var TypedReader) = discard

proc testA52() =
  # Manual writer selected (counter == 1) and emits scalar int instead of record.
  manualWriteCalls = 0
  var wo = WriteOnly()
  let ks = must(encode(wo, ParentScalarWrite(child: ScalarWriteChild(id: 7))))
  assert manualWriteCalls == 1 and ks == @["child"] and wo.ints == @[7'i64]
  # Reader still expects a record at /child -> fails with wrongType at /child.
  var tr = TypedReader(tokens: @[kRecStart, kInt, kRecEnd], keys: @["child"], ints: @[7'i64])
  let err1 = rejected(decode(tr, ParentScalarWrite))
  assert err1.kind == wrongType and err1.path == "/child"

  # Mirror: writer emits record {id: 9}, manual reader expects scalar string at /child.
  manualReadCalls = 0
  var wo2 = WriteOnly()
  let ks2 = must(encode(wo2, ParentScalarRead(child: ScalarReadChild(id: 9))))
  assert ks2 == @["child", "id"] and wo2.ints == @[9'i64]
  var tr2 = TypedReader(tokens: @[kRecStart, kRecStart, kInt, kRecEnd, kRecEnd],
                        keys: @["child", "id"], ints: @[9'i64])
  let err2 = rejected(decode(tr2, ParentScalarRead))
  assert manualReadCalls == 1 and err2.kind == wrongType and err2.path == "/child"

  # Positive control: explicit deserWith(AgreedCodec) fixes both directions.
  agreedWriteCalls = 0
  agreedReadCalls = 0
  var pw = PackedWriter()
  let bytes = must(encode(pw, ParentAgreed(child: ScalarWriteChild(id: 7))))
  assert agreedWriteCalls == 1 and bytes == @[107'u8]
  var pr = reader(bytes)
  let decoded = must(decode(pr, ParentAgreed))
  assert agreedReadCalls == 1 and decoded.child.id == 7

# ---------------------------------------------------------------------------
# A53: paired model with with(C), via(W), and manual container
# codec on WriteOnly and ReadOnly separately without instantiating opposite body
# ---------------------------------------------------------------------------
type
  ShiftCodec = object
  CodecRow {.serde.} = object
    n {.with(ShiftCodec).}: int
  ShiftedNum = distinct int
  ConvertRow {.serde.} = object
    n {.via(int).}: ShiftedNum
  CustomSeq = distinct seq[int]
  ContainerRow {.serde.} = object
    items: CustomSeq

proc serialize*[S: Serializer](s: var S; v: int; c: typedesc[ShiftCodec]) {.raises: SerdeFailure.} =
  serialize(s, v + 2)
proc deserialize*[D: Deserializer](d: var D; t: typedesc[int]; c: typedesc[ShiftCodec]): int {.raises: SerdeFailure.} =
  deserialize(d, int) - 2

func fromWire(x: int; t: typedesc[ShiftedNum]): ShiftedNum = ShiftedNum(x + 1)
func toWire(x: ShiftedNum; w: typedesc[int]): int = int(x) - 1

var customSeqWrites, customSeqReads: int
proc serialize*[S: Serializer](s: var S; xs: CustomSeq) {.raises: SerdeFailure.} =
  inc customSeqWrites
  serialize(s, seq[int](xs))
proc deserialize*[D: Deserializer](d: var D; t: typedesc[CustomSeq]): CustomSeq {.raises: SerdeFailure.} =
  inc customSeqReads
  CustomSeq(deserialize(d, seq[int]))

proc testA53() =
  var wo1 = WriteOnly()
  assert must(encode(wo1, CodecRow(n: 5))) == @["n"] and wo1.ints == @[7'i64]
  var ro1 = ReadOnly(keys: @["n"], ints: @[7'i64])
  assert must(decode(ro1, CodecRow)).n == 5

  var wo2 = WriteOnly()
  assert must(encode(wo2, ConvertRow(n: ShiftedNum(5)))) == @["n"] and wo2.ints == @[4'i64]
  var ro2 = ReadOnly(keys: @["n"], ints: @[4'i64])
  assert int(must(decode(ro2, ConvertRow)).n) == 5

  customSeqWrites = 0
  customSeqReads = 0
  var wo3 = WriteOnly()
  assert must(encode(wo3, ContainerRow(items: CustomSeq(@[3, 4])))) == @["items"] and wo3.ints == @[3'i64, 4]
  assert customSeqWrites == 1
  var ro3 = ReadOnly(keys: @["items"], ints: @[3'i64, 4])
  let got = must(decode(ro3, ContainerRow))
  assert customSeqReads == 1 and seq[int](got.items) == @[3, 4]

testA01()
testA02()
testA03()
testA04()
testA51()
testA52()
testA53()
