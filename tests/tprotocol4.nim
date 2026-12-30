## S22 Protocol 4 and `nextMatchedField` accelerator verification:
## A33, A34, A66, A85 (independent minimal 4th adapters + Tables), A86.
import checkcalls
import std/[assertions, tables]
import sersir, sersir/[keys, maps]

when SersirProtocolVersion != 4:
  {.error: "Expected Sersir Protocol 4".}

# ---- A85: Independent minimal 4th adapters (no accelerator, no skipValue, no peekKind, no Map) ----
type
  MiniNamedWriter {.serialize.} = object
    entries: seq[string]
  MiniNamedReader = object
    keys: seq[string]
    vals: seq[int]
    kpos, vpos, opens, closes: int

func recordMode*(s: MiniNamedWriter): NamedLayout = NamedLayout()
proc writeBool*(s: var MiniNamedWriter; x: bool) = s.entries.add($x)
proc writeInt*(s: var MiniNamedWriter; x: int64) = s.entries.add($x)
proc writeString*(s: var MiniNamedWriter; x: string) = s.entries.add(x)
proc writePresence*(s: var MiniNamedWriter; present: bool) = s.entries.add(if present: "+" else: "-")
proc beginSeq*(s: var MiniNamedWriter; count: int) = s.entries.add("[" & $count)
proc writeElement*(s: var MiniNamedWriter; index: ElementPosition) = discard
proc endSeq*(s: var MiniNamedWriter) = s.entries.add("]")
proc beginRecord*(s: var MiniNamedWriter; count: int) = s.entries.add("{" & $count)
proc writeField*(s: var MiniNamedWriter; index: RecordPosition; name: string) = s.entries.add(name & ":")
proc endRecord*(s: var MiniNamedWriter) = s.entries.add("}")
proc finishWrite*(s: var MiniNamedWriter): seq[string] = move(s.entries)

func recordMode*(d: MiniNamedReader): NamedLayout = NamedLayout()
proc readBool*(d: var MiniNamedReader): bool {.raises: SerdeFailure.} = reject(wrongType, "no bool")
proc readInt*(d: var MiniNamedReader): int64 {.raises: SerdeFailure.} =
  if d.vpos >= d.vals.len: reject(invalidSyntax, "eof")
  result = int64(d.vals[d.vpos])
  inc d.vpos
proc readString*(d: var MiniNamedReader): string {.raises: SerdeFailure.} = reject(wrongType, "no string")
proc readPresence*(d: var MiniNamedReader): bool = true
proc openSeq*(d: var MiniNamedReader): ContainerSize {.raises: SerdeFailure.} =
  if d.vpos >= d.vals.len: reject(invalidSyntax, "eof")
  let n = d.vals[d.vpos]
  inc d.vpos
  ExactCount(length: n)
proc nextElement*(d: var MiniNamedReader; index: ElementPosition;
    count: ContainerSize): bool {.raises: SerdeFailure.} = int(index) < count.exactSize()
proc closeSeq*(d: var MiniNamedReader) = discard
proc openRecord*(d: var MiniNamedReader) = inc d.opens
proc nextField*(d: var MiniNamedReader; index: RecordPosition; count: int): NamedField =
  if d.kpos >= d.keys.len: return NameEnd()
  result = ByName(name: d.keys[d.kpos])
  inc d.kpos
proc closeRecord*(d: var MiniNamedReader) = inc d.closes
proc finishRead*(d: var MiniNamedReader) {.raises: SerdeFailure.} =
  if d.vpos != d.vals.len or d.kpos != d.keys.len: reject(trailingData, "trailing")

type
  MiniPosWriter {.serialize.} = object
    vals: seq[int64]
  MiniPosReader = object
    vals: seq[int64]
    pos, opens, closes: int

func recordMode*(s: MiniPosWriter): PositionalLayout = PositionalLayout()
proc writeBool*(s: var MiniPosWriter; x: bool) = s.vals.add(if x: 1 else: 0)
proc writeInt*(s: var MiniPosWriter; x: int64) = s.vals.add(x)
proc writeString*(s: var MiniPosWriter; x: string) = s.vals.add(int64(x.len))
proc writePresence*(s: var MiniPosWriter; present: bool) = s.vals.add(if present: 1 else: 0)
proc beginSeq*(s: var MiniPosWriter; count: int) = s.vals.add(int64(count))
proc writeElement*(s: var MiniPosWriter; index: ElementPosition) = discard
proc endSeq*(s: var MiniPosWriter) = discard
proc beginRecord*(s: var MiniPosWriter; count: int) = s.vals.add(int64(count))
proc writeField*(s: var MiniPosWriter; index: RecordPosition; name: string) = discard
proc endRecord*(s: var MiniPosWriter) = discard
proc finishWrite*(s: var MiniPosWriter): seq[int64] = move(s.vals)

func recordMode*(d: MiniPosReader): PositionalLayout = PositionalLayout()
proc readBool*(d: var MiniPosReader): bool {.raises: SerdeFailure.} = d.readInt() != 0
proc readInt*(d: var MiniPosReader): int64 {.raises: SerdeFailure.} =
  if d.pos >= d.vals.len: reject(invalidSyntax, "eof")
  result = d.vals[d.pos]
  inc d.pos
proc readString*(d: var MiniPosReader): string {.raises: SerdeFailure.} = reject(wrongType, "no string")
proc readPresence*(d: var MiniPosReader): bool = true
proc openSeq*(d: var MiniPosReader): ContainerSize {.raises: SerdeFailure.} = ExactCount(length: int(d.readInt()))
proc nextElement*(d: var MiniPosReader; index: ElementPosition;
    count: ContainerSize): bool {.raises: SerdeFailure.} = int(index) < count.exactSize()
proc closeSeq*(d: var MiniPosReader) = discard
proc openRecord*(d: var MiniPosReader) {.raises: SerdeFailure.} =
  inc d.opens
  discard d.readInt()
proc nextField*(d: var MiniPosReader; index: RecordPosition; count: int): PositionalField =
  if int(index) < count: ByIndex(index: index)
  else: IndexEnd()
proc closeRecord*(d: var MiniPosReader) = inc d.closes
proc finishRead*(d: var MiniPosReader) {.raises: SerdeFailure.} =
  if d.pos != d.vals.len: reject(trailingData, "trailing")

type
  ScalarId = distinct int
  Inner {.serde.} = object
    key: ScalarId
  Envelope {.serde.} = object
    row: Inner

proc serialize*[S: Serializer](s: var S; x: ScalarId) {.raises: SerdeFailure.} =
  serialize(s, int(x))

proc deserialize*[D: Deserializer](d: var D; t: typedesc[ScalarId]): ScalarId {.raises: SerdeFailure.} =
  ScalarId(deserialize(d, int))

# The adapter and model can refer to the same declaration.
block writerAsModel:
  var named = default(MiniNamedWriter)
  assert must(encode(named, MiniNamedWriter(entries: @["x"]))) == @["{1", "entries:", "[1", "x", "]", "}"]
  var pos = default(MiniPosWriter)
  assert must(encode(pos, MiniPosWriter(vals: @[7'i64]))) == @[1'i64, 1, 7]

# Minimal named 4th adapter: basic record + Table[string, int] + seq[Table[string, int]]
block minimalNamed:
  var w = default(MiniNamedWriter)
  assert must(encode(w, Inner(key: ScalarId(7)))) == @["{1", "key:", "7", "}"]
  var r = MiniNamedReader(keys: @["key"], vals: @[7])
  let v = must(decode(r, Inner))
  assert int(v.key) == 7 and r.opens == 1 and r.closes == 1
  var rt = MiniNamedReader(keys: @["a", "b"], vals: @[1, 2])
  let t = must(decode(rt, Table[string, int]))
  assert t.getOrDefault("a") == 1 and t.getOrDefault("b") == 2 and rt.opens == 1 and rt.closes == 1
  var rst = MiniNamedReader(keys: @["x"], vals: @[1, 9])
  let st = must(decode(rst, seq[Table[string, int]]))
  assert st.len == 1 and st[0].getOrDefault("x") == 9

# Minimal positional 4th adapter: nested record + scalar codec
block minimalPositional:
  var w = default(MiniPosWriter)
  assert must(encode(w, Envelope(row: Inner(key: ScalarId(7))))) == @[1'i64, 1, 7]
  var r = MiniPosReader(vals: @[1'i64, 1, 7])
  let env = must(decode(r, Envelope))
  assert int(env.row.key) == 7 and r.opens == 2 and r.closes == 2

# ---- A33, A34, A66, A86: Test adapter WITHOUT and WITH nextMatchedField ----
type
  EventItem = object
    key: string
    isStr: bool
    num: int
    str: string

  BaseEventReader = object
    items: seq[EventItem]
    pos, reads, skips, opens, closes, fieldCalls: int
    limit: int

  AccelEventReader = object
    items: seq[EventItem]
    pos, reads, skips, opens, closes, matchCalls: int
    limit: int
    allowEarlySkip: bool
    spoofMode: int # 0=normal, 1=outOfBoundsHigh, 2=outOfBoundsNeg, 3=illegalSkip

func evInt(k: string; v: int): EventItem = EventItem(key: k, isStr: false, num: v)
func evStr(k, v: string): EventItem = EventItem(key: k, isStr: true, str: v)

func recordMode*(d: BaseEventReader): NamedLayout = NamedLayout()
proc openRecord*(d: var BaseEventReader) = inc d.opens
proc closeRecord*(d: var BaseEventReader) = inc d.closes
proc readInt*(d: var BaseEventReader): int64 {.raises: SerdeFailure.} =
  let idx = d.pos - 1
  if idx < 0 or idx >= d.items.len or d.items[idx].isStr: reject(wrongType, "expected int")
  inc d.reads
  int64(d.items[idx].num)
proc readString*(d: var BaseEventReader): string {.raises: SerdeFailure.} =
  let idx = d.pos - 1
  if idx < 0 or idx >= d.items.len or not d.items[idx].isStr: reject(wrongType, "expected string")
  inc d.reads
  d.items[idx].str
proc readBool*(d: var BaseEventReader): bool {.raises: SerdeFailure.} = reject(wrongType, "no bool")
proc readPresence*(d: var BaseEventReader): bool = true
proc openSeq*(d: var BaseEventReader): ContainerSize {.raises: SerdeFailure.} = reject(wrongType, "no seq")
proc nextElement*(d: var BaseEventReader; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq*(d: var BaseEventReader) = discard
proc skipValue*(d: var BaseEventReader) {.raises: SerdeFailure.} =
  let idx = d.pos - 1
  if idx < 0 or idx >= d.items.len: reject(invalidSyntax, "eof")
  if d.items[idx].num == -999: reject(outOfRange, "limit hit")
  inc d.skips
proc finishRead*(d: var BaseEventReader) {.raises: SerdeFailure.} =
  if d.pos != d.items.len: reject(trailingData, "trailing")
proc nextField*(d: var BaseEventReader; index: RecordPosition; count: int): NamedField {.raises: SerdeFailure.} =
  inc d.fieldCalls
  if d.pos >= d.items.len: return NameEnd()
  let k = d.items[d.pos].key
  inc d.pos
  if d.limit > 0 and k.len > d.limit: reject(outOfRange, "key limit")
  ByName(name: k)

func recordMode*(d: AccelEventReader): NamedLayout = NamedLayout()
proc openRecord*(d: var AccelEventReader) = inc d.opens
proc closeRecord*(d: var AccelEventReader) = inc d.closes
proc readInt*(d: var AccelEventReader): int64 {.raises: SerdeFailure.} =
  let idx = d.pos - 1
  if idx < 0 or idx >= d.items.len or d.items[idx].isStr: reject(wrongType, "expected int")
  inc d.reads
  int64(d.items[idx].num)
proc readString*(d: var AccelEventReader): string {.raises: SerdeFailure.} =
  let idx = d.pos - 1
  if idx < 0 or idx >= d.items.len or not d.items[idx].isStr: reject(wrongType, "expected string")
  inc d.reads
  d.items[idx].str
proc readBool*(d: var AccelEventReader): bool {.raises: SerdeFailure.} = reject(wrongType, "no bool")
proc readPresence*(d: var AccelEventReader): bool = true
proc openSeq*(d: var AccelEventReader): ContainerSize {.raises: SerdeFailure.} = reject(wrongType, "no seq")
proc nextElement*(d: var AccelEventReader; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq*(d: var AccelEventReader) = discard
proc skipValue*(d: var AccelEventReader) {.raises: SerdeFailure.} =
  let idx = d.pos - 1
  if idx < 0 or idx >= d.items.len: reject(invalidSyntax, "eof")
  if d.items[idx].num == -999: reject(outOfRange, "limit hit")
  inc d.skips
proc finishRead*(d: var AccelEventReader) {.raises: SerdeFailure.} =
  if d.pos != d.items.len: reject(trailingData, "trailing")
proc nextField*(d: var AccelEventReader; index: RecordPosition; count: int): NamedField {.raises: SerdeFailure.} =
  if d.pos >= d.items.len: return NameEnd()
  let k = d.items[d.pos].key
  inc d.pos
  if d.limit > 0 and k.len > d.limit: reject(outOfRange, "key limit")
  ByName(name: k)

proc nextMatchedField*(d: var AccelEventReader; index: RecordPosition; names: openArray[string];
    expected: SpellingHint; plan: openArray[KeyPlanEntry]; canSkip: bool): MatchedField {.raises: SerdeFailure.} =
  inc d.matchCalls
  if d.pos >= d.items.len: return MatchEnd()
  let k = d.items[d.pos].key
  inc d.pos
  if d.limit > 0 and k.len > d.limit: reject(outOfRange, "key limit")
  if d.spoofMode == 1: return MatchHit(spelling: SpellingId(names.len))
  if d.spoofMode == 2: return MatchHit(spelling: SpellingId(-1))
  if d.spoofMode == 3: return MatchSkipped()
  let hit = matchKey(k, names, plan)
  if hit.found: return MatchHit(spelling: hit.id)
  if canSkip and d.allowEarlySkip:
    atPath(k): d.skipValue()
    return MatchSkipped()
  MatchUnknown(name: k)

var unknownSeen {.threadvar.}: seq[string]
proc logUnknown(key: string) = unknownSeen.add key

type
  Pair {.serde.} = object
    a, b: int
  Empty {.serde.} = object
  EmptyStrict {.serde(denyUnknownFields).} = object
  EmptyCb {.serde(onUnknownKeys(logUnknown)).} = object
  TaggedSum {.serde(tag("type")).} = object
    case
    of EmptyArm: discard
    of FullArm: id: int
  TaggedSumCb {.serde(tag("type"), onUnknownKeys(logUnknown)).} = object
    case
    of EmptyCbArm: discard
    of FullCbArm: id: int

# A33: Base vs Accel (with early skip) produce identical values, skips, limits, and paths.
block a33Parity:
  let evs = @[evInt("extra1", 1), evInt("b", 20), evInt("extra2", 2), evInt("a", 10)]
  var b = BaseEventReader(items: evs)
  var a = AccelEventReader(items: evs, allowEarlySkip: true)
  let vb = must(decode(b, Pair))
  let va = must(decode(a, Pair))
  assert vb == va and vb.a == 10 and vb.b == 20
  assert b.reads == 2 and a.reads == 2 and b.skips == 2 and a.skips == 2
  assert b.opens == 1 and b.closes == 1 and a.opens == 1 and a.closes == 1
  # Limit failure during skip has identical kind and path.
  let limEvs = @[evInt("bad/key~", -999), evInt("a", 1), evInt("b", 2)]
  var bl = BaseEventReader(items: limEvs)
  var al = AccelEventReader(items: limEvs, allowEarlySkip: true)
  let eb = rejected(decode(bl, Pair))
  let ea = rejected(decode(al, Pair))
  assert eb.kind == outOfRange and eb.path == "/bad~1key~0"
  assert ea.kind == eb.kind and ea.path == eb.path

# A34: Empty known key set with ignore, strict, and callback.
block a34Empty:
  var aIgn = AccelEventReader(items: @[evInt("x", 1), evInt("y", 2)], allowEarlySkip: true)
  discard must(decode(aIgn, Empty))
  assert aIgn.skips == 2 and aIgn.closes == 1

  var aStrict = AccelEventReader(items: @[evInt("boom/a", 1)], allowEarlySkip: true)
  let es = rejected(decode(aStrict, EmptyStrict))
  assert es.kind == unknownField and es.path == "/boom~1a" and aStrict.skips == 0

  unknownSeen = @[]
  var aCb = AccelEventReader(items: @[evInt("k1", 1), evInt("k2", 2)], allowEarlySkip: true)
  discard must(decode(aCb, EmptyCb))
  assert unknownSeen == @["k1", "k2"] and aCb.skips == 2 and aCb.closes == 1

# A66: Repeated internal tag `type` after unknown field on BOTH empty and non-empty variants.
block a66DuplicateInternalTag:
  template checkDup(M, armName, extraFields: untyped) {.untyped.} =
    let evs = @[evStr("type", armName), evInt("unknown", 1)] & extraFields & @[evStr("type", armName)]
    var b = BaseEventReader(items: evs)
    let eb = rejected(decode(b, M))
    assert eb.kind == duplicateField and eb.path == "/type"
    # Second tag value was NOT read.
    assert b.reads == 1 + extraFields.len

    var a = AccelEventReader(items: evs, allowEarlySkip: true)
    let ea = rejected(decode(a, M))
    assert ea.kind == duplicateField and ea.path == "/type"
    assert a.reads == 1 + extraFields.len

  let emptyExtra: seq[EventItem] = @[]
  checkDup(TaggedSum, "EmptyArm", emptyExtra)
  checkDup(TaggedSum, "FullArm", @[evInt("id", 7)])

  # Callback must NOT receive the duplicate `type` tag (only the real unknown key).
  unknownSeen = @[]
  var ac = AccelEventReader(items: @[evStr("type", "EmptyCbArm"), evInt("other", 1), evStr("type", "EmptyCbArm")],
    allowEarlySkip: true)
  let ec = rejected(decode(ac, TaggedSumCb))
  assert ec.kind == duplicateField and ec.path == "/type"
  assert unknownSeen == @["other"]

  # Control: genuine unknown field without repeated tag succeeds on both empty and non-empty arms.
  var okEmpty = AccelEventReader(items: @[evStr("type", "EmptyArm"), evInt("other", 1)], allowEarlySkip: true)
  case must(decode(okEmpty, TaggedSum))
  of EmptyArm(): assert okEmpty.skips == 1
  else: assert false
  var okFull = AccelEventReader(items: @[evStr("type", "FullArm"), evInt("other", 1), evInt("id", 5)],
    allowEarlySkip: true)
  case must(decode(okFull, TaggedSum))
  of FullArm(id): assert id == 5 and okFull.skips == 1
  else: assert false

# A86: Spoofed accelerator returning out-of-bounds SpellingId or illegal MatchSkipped.
block a86SpoofedAccelerator:
  # Out-of-bounds high SpellingId (non-empty and empty record)
  var hi = AccelEventReader(items: @[evInt("a", 1)], spoofMode: 1)
  assert rejected(decode(hi, Pair)).kind == invalidValue and hi.reads == 0
  var hiEmpty = AccelEventReader(items: @[evInt("x", 1)], spoofMode: 1)
  assert rejected(decode(hiEmpty, Empty)).kind == invalidValue and hiEmpty.reads == 0

  # Negative SpellingId
  var neg = AccelEventReader(items: @[evInt("a", 1)], spoofMode: 2)
  assert rejected(decode(neg, Pair)).kind == invalidValue and neg.reads == 0

  # Illegal MatchSkipped in strict mode, callback mode, and internal tag mode
  var illStrict = AccelEventReader(items: @[evInt("x", 1)], spoofMode: 3)
  assert rejected(decode(illStrict, EmptyStrict)).kind == invalidValue
  var illCb = AccelEventReader(items: @[evInt("x", 1)], spoofMode: 3)
  assert rejected(decode(illCb, EmptyCb)).kind == invalidValue
  var illTag = AccelEventReader(items: @[evStr("type", "FullArm"), evInt("x", 1)], spoofMode: 3)
  assert rejected(decode(illTag, TaggedSum)).kind == invalidValue

  # Single MatchEnd / single closeRecord confirmation on empty input
  var done = AccelEventReader(items: @[])
  discard must(decode(done, Empty))
  assert done.matchCalls == 1 and done.opens == 1 and done.closes == 1
