## S25 direct flatten of native untagged sums: multi-child composition,
## dependent flattened child, constructor graph counts, aliases, and effect order
## (A91, A92, A93, A94, A95).
{.feature: "assumeSync".}
import checkcalls
import std/[assertions, opt, strutils]
import sersir
import sersir/plugin/markers
from named import Named, KeyWriter, script
from packed import PackedWriter, reader

# ---------------------------------------------------------------------------
# A94: Two independent flattened native untagged sums + parent explicit case +
# dependent flattened native untagged sum inside active arm!
# ---------------------------------------------------------------------------
var trace: seq[string] = @[]

proc makeNote(): string =
  trace.add "N"
  "default-note"

proc makeDepDef(): int =
  trace.add "D"
  77

proc boom(): int {.raises: SerdeFailure.} =
  trace.add "BOOM"
  reject(invalidValue, "inactive branch factory must not run")

type
  TargetA {.serde(flattenable, untagged, renameAll(SnakeCase)).} = object
    case
    of ById:
      chatId {.aliases("cid").}: int
      messageId: int
    of ByInline:
      inlineId: string

  TargetB {.serde(flattenable, untagged, renameAll(KebabCase)).} = object
    case
    of Metric:
      metricKey {.aliases("mk").}: string
      metricVal: int
    of NoMetric:
      discard

  DepSum {.serde(flattenable, untagged, renameAll(SnakeCase)).} = object
    case
    of Photo:
      photoId: string
      photoRank {.defaultWith(makeDepDef).}: int
    of Video:
      videoId: string

  # Parent has: 2 independent flattened native untagged sums (2 + 2 ctors) +
  # 1 explicit bool case (2 ctors) with 1 dependent flattened native untagged sum (2 ctors)!
  # Constructor graph total: Row=2, Parts=2+2+2=6 -> ctors=2+6 (NOT 2*2*2*2 = 16!).
  Composite {.serde(renameAll(CamelCase)).} = object
    targetA {.flatten.}: TargetA
    targetB {.flatten.}: TargetB
    noteText {.defaultWith(makeNote).}: string
    case hasMedia: bool
    of true:
      media {.flatten.}: DepSum
    else:
      plainCode {.defaultWith(boom).}: int

assert "ctors=2+6" in ssPlanDump((Composite, ))
assert "namedOnly=true" in ssPlanDump((Composite, ))

# Minimal typed named reader supporting bool + int + string
type
  VKind = enum
    vkBool, vkInt, vkStr
  V = object
    kind: VKind
    b: bool
    i: int64
    s: string
  RichReader = object
    keys: seq[string]
    vals: seq[V]
    kpos, vpos: int

func vb(b: bool): V = V(kind: vkBool, b: b)
func vi(i: int64): V = V(kind: vkInt, i: i)
func vs(s: string): V = V(kind: vkStr, s: s)

func recordMode*(r: RichReader): NamedLayout = NamedLayout()
proc readBool*(r: var RichReader): bool {.raises: SerdeFailure.} =
  if r.vpos >= r.vals.len or r.vals[r.vpos].kind != vkBool: reject(wrongType, "expected bool")
  result = r.vals[r.vpos].b
  inc r.vpos
proc readInt*(r: var RichReader): int64 {.raises: SerdeFailure.} =
  if r.vpos >= r.vals.len or r.vals[r.vpos].kind != vkInt: reject(wrongType, "expected int")
  result = r.vals[r.vpos].i
  inc r.vpos
proc readString*(r: var RichReader): string {.raises: SerdeFailure.} =
  if r.vpos >= r.vals.len or r.vals[r.vpos].kind != vkStr: reject(wrongType, "expected string")
  result = r.vals[r.vpos].s
  inc r.vpos
proc readPresence*(r: var RichReader): bool = true
proc openSeq*(r: var RichReader): ContainerSize = ExactCount(length: 0)
proc nextElement*(r: var RichReader; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq*(r: var RichReader) = discard
proc openRecord*(r: var RichReader) = discard
proc nextField*(r: var RichReader; index: RecordPosition; count: int): NamedField =
  if r.kpos >= r.keys.len: return NameEnd()
  result = ByName(name: r.keys[r.kpos])
  inc r.kpos
proc closeRecord*(r: var RichReader) = discard
proc skipValue*(r: var RichReader) =
  if r.vpos < r.vals.len: inc r.vpos
proc finishRead*(r: var RichReader) = discard

proc testA94Combinations() =
  # Combo 1: TargetA.ById (via alias cid) + TargetB.Metric (via alias mk) + hasMedia=true + DepSum.Photo
  trace.setLen(0)
  var d1 = RichReader(
    keys: @["photo_id", "mk", "metric-val", "hasMedia", "message_id", "cid"],
    vals: @[vs("p1"), vs("cpu"), vi(90), vb(true), vi(42), vi(7)]
  )
  let c1 = must(decode(d1, Composite))
  case c1.targetA
  of ById(cid, mid): assert cid == 7 and mid == 42
  of ByInline(): assert false
  case c1.targetB
  of Metric(k, v): assert k == "cpu" and v == 90
  of NoMetric(): assert false
  assert c1.noteText == "default-note" and c1.hasMedia and trace == @["N", "D"]
  case c1.media
  of Photo(pid, rank): assert pid == "p1" and rank == 77
  of Video(): assert false

  var kw1 = default(KeyWriter)
  assert must(encode(kw1, c1)) ==
      @["chat_id", "message_id", "metric-key", "metric-val", "noteText", "hasMedia", "photo_id", "photo_rank"]

  # Combo 2: TargetA.ByInline + TargetB.NoMetric (empty fallback!) + hasMedia=false (DepSum NOT built!)
  trace.setLen(0)
  var d2 = RichReader(
    keys: @["plainCode", "hasMedia", "inline_id"],
    vals: @[vi(5), vb(false), vs("ABC")]
  )
  let c2 = must(decode(d2, Composite))
  case c2.targetA
  of ByInline(id): assert id == "ABC"
  of ById(): assert false
  case c2.targetB
  of NoMetric(): discard
  of Metric(): assert false
  assert c2.noteText == "default-note" and not c2.hasMedia and c2.plainCode == 5 and trace == @["N"]

  var kw2 = default(KeyWriter)
  assert must(encode(kw2, c2)) == @["inline_id", "noteText", "hasMedia", "plainCode"]

  # Combo 3: TargetA.ByInline + TargetB.NoMetric + hasMedia=true + DepSum.Video
  trace.setLen(0)
  var d3 = RichReader(
    keys: @["video_id", "hasMedia", "inline_id", "noteText"],
    vals: @[vs("v9"), vb(true), vs("XYZ"), vs("custom")]
  )
  let c3 = must(decode(d3, Composite))
  assert c3.noteText == "custom" and c3.hasMedia and trace.len == 0
  case c3.media
  of Video(vid): assert vid == "v9"
  of Photo(): assert false

  # Error 1: Conflict in TargetA does not blame TargetB; path is 2nd conflicting key (/inline_id)
  var dConfA = RichReader(keys: @["cid", "inline_id", "hasMedia", "plainCode"],
                          vals: @[vi(1), vs("x"), vb(false), vi(2)])
  let eConfA = rejected(decode(dConfA, Composite))
  assert eConfA.kind == invalidValue and eConfA.path == "/inline_id"

  # Error 2: Conflict in dependent DepSum -> invalidValue on 2nd key (/video_id)
  var dConfDep = RichReader(keys: @["inline_id", "hasMedia", "photo_id", "video_id"],
                            vals: @[vs("x"), vb(true), vs("p"), vs("v")])
  let eConfDep = rejected(decode(dConfDep, Composite))
  assert eConfDep.kind == invalidValue and eConfDep.path == "/video_id"

  # Error 3: Supplying dependent DepSum key when hasMedia=false -> invalidValue /photo_id
  var dInactDep = RichReader(keys: @["inline_id", "hasMedia", "plainCode", "photo_id"],
                             vals: @[vs("x"), vb(false), vi(1), vs("p")])
  let eInactDep = rejected(decode(dInactDep, Composite))
  assert eInactDep.kind == invalidValue and eInactDep.path == "/photo_id"

  # Error 4: Missing DepSum evidence when hasMedia=true -> invalidValue at root ""
  var dNoDep = RichReader(keys: @["inline_id", "hasMedia"], vals: @[vs("x"), vb(true)])
  let eNoDep = rejected(decode(dNoDep, Composite))
  assert eNoDep.kind == invalidValue and eNoDep.path == ""

# ---------------------------------------------------------------------------
# A95 positive controls: ordinary nested external/internal/adjacent sums still
# work alongside flattened untagged sums, and explicit positional case is unaffected!
# ---------------------------------------------------------------------------
type
  ExtSum {.serde(renameAll(CamelCase)).} = object
    case
    of One: a: int
    of Two: discard

  IntSum {.serde(tag("type"), renameAll(CamelCase)).} = object
    case
    of One: a: int
    of Two: discard

  AdjSum {.serde(tag("type"), content("data"), renameAll(CamelCase)).} = object
    case
    of One: a: int
    of Two: discard

  OrdinaryHost {.serde.} = object
    extField: ExtSum
    intField: IntSum
    adjField: AdjSum

  PosFlatChild {.serde(flattenable).} = object
    case on: bool
    of true: v: int
    else: discard

  PosHost {.serde.} = object
    child {.flatten.}: PosFlatChild

proc testA95Controls() =
  var kw = default(KeyWriter)
  assert must(encode(kw, OrdinaryHost(extField: ExtSum.One(a: 1), intField: IntSum.Two(),
                                      adjField: AdjSum.One(a: 2)))) ==
      @["extField", "one", "a", "intField", "type", "adjField", "type", "data", "a"]

  var pw = default(PackedWriter)
  let raw = must(encode(pw, PosHost(child: PosFlatChild(on: true, v: 9))))
  assert raw == @[1'u8, 9]
  var pr = reader(raw)
  let dec = must(decode(pr, PosHost))
  assert dec.child.on and dec.child.v == 9

testA94Combinations()
testA95Controls()
