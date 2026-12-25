## Variant tagging layouts and key-based untagged selection (S28: A63, A78, A79, A80, A81).
{.feature: "assumeSync".}
import checkcalls
import std/[assertions, opt]
import sersir, sersir/keys
from named import Named, KeyWriter, script
from packed import PackedWriter, reader

# ---------------------------------------------------------------------------
# Minimal null-aware & MatchedFields-capable named adapters to test:
# - bare required Opt[T] with explicit null as valid untagged anchor (A81)
# - omitNone + required sibling inside untagged branches & flatten (A63)
# - MatchedFields accelerator with internal tag duplicate rejection (A79)
# - conflicting untagged branch path reporting on 2nd conflicting key (A80)
# ---------------------------------------------------------------------------
type
  ValKind = enum
    vkNull, vkBool, vkInt, vkStr
  Val = object
    kind: ValKind
    b: bool
    i: int64
    s: string

  VarWriter = object
    keys: seq[string]
    vals: seq[Val]

  VarReader = object
    keys: seq[string]
    vals: seq[Val]
    kpos: int
    vpos: int
    skipped: int

  MatchedVarReader = object
    inner: VarReader

func vNull(): Val = Val(kind: vkNull)
func vBool(b: bool): Val = Val(kind: vkBool, b: b)
func vInt(i: int64): Val = Val(kind: vkInt, i: i)
func vStr(s: string): Val = Val(kind: vkStr, s: s)

func recordMode*(w: VarWriter): NamedLayout = NamedLayout()
proc writeBool*(w: var VarWriter; v: bool) = w.vals.add vBool(v)
proc writeInt*(w: var VarWriter; v: int64) = w.vals.add vInt(v)
proc writeString*(w: var VarWriter; v: string) = w.vals.add vStr(v)
proc writePresence*(w: var VarWriter; present: bool) =
  if not present: w.vals.add vNull()
proc beginSeq*(w: var VarWriter; count: int) = discard
proc writeElement*(w: var VarWriter; index: ElementPosition) = discard
proc endSeq*(w: var VarWriter) = discard
proc beginRecord*(w: var VarWriter; count: int) = discard
proc writeField*(w: var VarWriter; index: RecordPosition; name: string) = w.keys.add name
proc endRecord*(w: var VarWriter) = discard
proc finishWrite*(w: var VarWriter): seq[string] = w.keys

func recordMode*(r: VarReader): NamedLayout = NamedLayout()
proc readBool*(r: var VarReader): bool {.raises: SerdeFailure.} =
  if r.vpos >= r.vals.len or r.vals[r.vpos].kind != vkBool: reject(wrongType, "expected bool")
  result = r.vals[r.vpos].b
  inc r.vpos
proc readInt*(r: var VarReader): int64 {.raises: SerdeFailure.} =
  if r.vpos >= r.vals.len or r.vals[r.vpos].kind != vkInt: reject(wrongType, "expected int")
  result = r.vals[r.vpos].i
  inc r.vpos
proc readString*(r: var VarReader): string {.raises: SerdeFailure.} =
  if r.vpos >= r.vals.len or r.vals[r.vpos].kind != vkStr: reject(wrongType, "expected string")
  result = r.vals[r.vpos].s
  inc r.vpos
proc readPresence*(r: var VarReader): bool {.raises: SerdeFailure.} =
  if r.vpos >= r.vals.len: reject(invalidSyntax, "unexpected end")
  if r.vals[r.vpos].kind == vkNull:
    inc r.vpos
    return false
  result = true
proc openSeq*(r: var VarReader): ContainerSize = ExactCount(length: 0)
proc nextElement*(r: var VarReader; index: ElementPosition; count: ContainerSize): bool = false
proc closeSeq*(r: var VarReader) = discard
proc openRecord*(r: var VarReader) = discard
proc nextField*(r: var VarReader; index: RecordPosition; count: int): NamedField =
  if r.kpos >= r.keys.len: return NameEnd()
  result = ByName(name: r.keys[r.kpos])
  inc r.kpos
proc closeRecord*(r: var VarReader) = discard
proc skipValue*(r: var VarReader) =
  inc r.skipped
  if r.vpos < r.vals.len: inc r.vpos
proc finishRead*(r: var VarReader) = discard

func recordMode*(r: MatchedVarReader): NamedLayout = NamedLayout()
proc readBool*(r: var MatchedVarReader): bool {.raises: SerdeFailure.} = r.inner.readBool()
proc readInt*(r: var MatchedVarReader): int64 {.raises: SerdeFailure.} = r.inner.readInt()
proc readString*(r: var MatchedVarReader): string {.raises: SerdeFailure.} = r.inner.readString()
proc readPresence*(r: var MatchedVarReader): bool {.raises: SerdeFailure.} = r.inner.readPresence()
proc openSeq*(r: var MatchedVarReader): ContainerSize = r.inner.openSeq()
proc nextElement*(r: var MatchedVarReader; index: ElementPosition; count: ContainerSize): bool =
  r.inner.nextElement(index, count)
proc closeSeq*(r: var MatchedVarReader) = r.inner.closeSeq()
proc openRecord*(r: var MatchedVarReader) = r.inner.openRecord()
proc nextField*(r: var MatchedVarReader; index: RecordPosition; count: int): NamedField =
  r.inner.nextField(index, count)
proc closeRecord*(r: var MatchedVarReader) = r.inner.closeRecord()
proc skipValue*(r: var MatchedVarReader) = r.inner.skipValue()
proc finishRead*(r: var MatchedVarReader) = r.inner.finishRead()
proc nextMatchedField*(r: var MatchedVarReader; index: RecordPosition; names: openArray[string];
    expected: SpellingHint; plan: openArray[KeyPlanEntry]; canSkip: bool): MatchedField {.raises: SerdeFailure.} =
  case r.inner.nextField(index, names.len)
  of NameEnd(): return MatchEnd()
  of ByName(key):
    let hit = matchKey(key.toOpenArray(), names, plan)
    if hit.found: return MatchHit(spelling: hit.id)
    if canSkip:
      atPath(key): r.inner.skipValue()
      return MatchSkipped()
    result = MatchUnknown(name: key)

# ---------------------------------------------------------------------------
# A78: External, internal, adjacent, untagged native sums; empty variants;
# shared fields before AND after native case; mixed native + explicit case
# (shared field allowed before native case); positional external control.
# ---------------------------------------------------------------------------
type
  ExternalSum {.serde(renameAll(CamelCase)).} = object
    header: int
    case
    of Circle: radius: int
    of Point: discard
    footer: int

  InternalSum {.serde(tag("type"), renameAll(CamelCase)).} = object
    header: int
    case
    of Circle: radius: int
    of Point: discard
    footer: int

  AdjacentSum {.serde(tag("type"), content("data"), renameAll(CamelCase)).} = object
    header: int
    case
    of Circle: radius: int
    of Point: discard
    footer: int

  MixedOrder {.serde(renameAll(CamelCase)).} = object
    header: int
    case
    of Alpha: a: int
    of Beta: discard
    case flag: bool
    of true: extra: int
    else: discard
    footer: int

  MixedInternal {.serde(tag("kind"), renameAll(CamelCase)).} = object
    header: int
    case
    of Alpha: a: int
    of Beta: discard
    case flag: bool
    of true: extra: int
    else: discard
    footer: int

proc testA78() =
  # External with shared fields before and after native case (named + positional)
  var kw1 = default(KeyWriter)
  assert must(encode(kw1, ExternalSum.Circle(header: 1, radius: 10, footer: 2))) ==
      @["circle", "header", "radius", "footer"]
  var kw2 = default(KeyWriter)
  assert must(encode(kw2, ExternalSum.Point(header: 3, footer: 4))) == @["point", "header", "footer"]

  var pw1 = default(PackedWriter)
  assert must(encode(pw1, ExternalSum.Circle(header: 1, radius: 10, footer: 2))) == @[0'u8, 1, 10, 2]
  var pr1 = reader([0'u8, 1, 10, 2])
  let dec1 = must(decode(pr1, ExternalSum))
  case dec1
  of Circle(r): assert dec1.header == 1 and r == 10 and dec1.footer == 2
  of Point(): assert false

  var pw2 = default(PackedWriter)
  assert must(encode(pw2, ExternalSum.Point(header: 3, footer: 4))) == @[1'u8, 3, 4]
  var pr2 = reader([1'u8, 3, 4])
  let dec2 = must(decode(pr2, ExternalSum))
  case dec2
  of Point(): assert dec2.header == 3 and dec2.footer == 4
  of Circle(): assert false

  # Internal with shared fields before & after
  var kw3 = default(KeyWriter)
  assert must(encode(kw3, InternalSum.Circle(header: 1, radius: 10, footer: 2))) ==
      @["type", "header", "radius", "footer"]
  var ir = VarReader(keys: @["type", "footer", "radius", "header"],
                     vals: @[vStr("circle"), vInt(2), vInt(10), vInt(1)])
  let decI = must(decode(ir, InternalSum))
  case decI
  of Circle(r): assert decI.header == 1 and r == 10 and decI.footer == 2
  of Point(): assert false

  # Adjacent with shared fields before & after (tag & content NOT styled by CamelCase)
  var kw4 = default(KeyWriter)
  assert must(encode(kw4, AdjacentSum.Point(header: 7, footer: 8))) == @["type", "data", "header", "footer"]

  # Object with shared field BEFORE native case AND explicit case AFTER native case
  var kw5 = default(KeyWriter)
  let mixA = MixedOrder.Alpha(header: 1, a: 2, flag: true, extra: 3, footer: 4)
  assert must(encode(kw5, mixA)) == @["alpha", "header", "a", "flag", "extra", "footer"]
  var pw5 = default(PackedWriter)
  assert must(encode(pw5, mixA)) == @[0'u8, 1, 1, 2, 3, 4]
  var pr5 = reader([0'u8, 1, 1, 2, 3, 4])
  let decMix = must(decode(pr5, MixedOrder))
  case decMix
  of Alpha(a): assert decMix.header == 1 and a == 2 and decMix.flag and decMix.extra == 3 and decMix.footer == 4
  of Beta(): assert false

  var pw6 = default(PackedWriter)
  let mixB = MixedOrder.Beta(header: 9, flag: false, footer: 8)
  assert must(encode(pw6, mixB)) == @[1'u8, 0, 9, 8]
  var pr6 = reader([1'u8, 0, 9, 8])
  let decMixB = must(decode(pr6, MixedOrder))
  case decMixB
  of Beta(): assert decMixB.header == 9 and not decMixB.flag and decMixB.footer == 8
  of Alpha(): assert false

  var miR = VarReader(keys: @["kind", "footer", "extra", "flag", "a", "header"],
                      vals: @[vStr("alpha"), vInt(4), vInt(3), vBool(true), vInt(2), vInt(1)])
  let decMI = must(decode(miR, MixedInternal))
  case decMI
  of Alpha(a): assert decMI.header == 1 and a == 2 and decMI.flag and decMI.extra == 3 and decMI.footer == 4
  of Beta(): assert false

# ---------------------------------------------------------------------------
# A79: Internal & adjacent tag/content ordering, unknown tag, duplicate tag
# (both plain NamedDeserializer and MatchedFields), wrong payload key ->
# invalidValue on that key (never skipped as unknown!), non-styled tag/content.
# ---------------------------------------------------------------------------
type
  StyledTagSum {.serde(tag("My_Tag/1~"), content("My_Data/2~"), renameAll(SnakeCase)).} = object
    case
    of BigCircle: circleRadius: int
    of EmptyUnit: discard

  InternalIgnore {.serde(tag("type"), renameAll(CamelCase)).} = object
    case
    of Circle: radius: int
    of Point: discard

proc testA79() =
  # Tag and content keys are verbatim (not restyled by SnakeCase)
  var kw = default(KeyWriter)
  assert must(encode(kw, StyledTagSum.BigCircle(circleRadius: 5))) == @["My_Tag/1~", "My_Data/2~", "circle_radius"]

  # Tag not first -> invalidValue on the wrong first key (never skipped!)
  var d1 = VarReader(keys: @["radius", "type"], vals: @[vInt(10), vStr("circle")])
  let e1 = rejected(decode(d1, InternalIgnore))
  assert e1.kind == invalidValue and e1.path == "/radius"

  var d2 = VarReader(keys: @["My_Data/2~", "My_Tag/1~"], vals: @[vStr("big_circle")])
  let e2 = rejected(decode(d2, StyledTagSum))
  assert e2.kind == invalidValue and e2.path == "/My_Data~12~0"

  # Unknown constructor tag -> invalidValue on the actual (escaped) tag key
  var d3 = VarReader(keys: @["My_Tag/1~"], vals: @[vStr("BigCircle")])
  let e3 = rejected(decode(d3, StyledTagSum))
  assert e3.kind == invalidValue and e3.path == "/My_Tag~11~0"

  # Duplicate tag in internal sum -> duplicateField on /type (plain AND MatchedFields!)
  var d4 = VarReader(keys: @["type", "type"], vals: @[vStr("point"), vStr("point")])
  let e4 = rejected(decode(d4, InternalIgnore))
  assert e4.kind == duplicateField and e4.path == "/type"

  var d4m = MatchedVarReader(inner: VarReader(keys: @["type", "type"], vals: @[vStr("point"), vStr("point")]))
  let e4m = rejected(decode(d4m, InternalIgnore))
  assert e4m.kind == duplicateField and e4m.path == "/type" and d4m.inner.skipped == 0

  # Duplicate tag in adjacent sum -> duplicateField on escaped tag key
  var d5 = VarReader(keys: @["My_Tag/1~", "My_Tag/1~"], vals: @[vStr("empty_unit"), vStr("empty_unit")])
  let e5 = rejected(decode(d5, StyledTagSum))
  assert e5.kind == duplicateField and e5.path == "/My_Tag~11~0"

  # Wrong adjacent payload key -> invalidValue on that wrong key (NOT unknownField, NOT skipped!)
  var d6 = VarReader(keys: @["My_Tag/1~", "wrong/key~"], vals: @[vStr("empty_unit")])
  let e6 = rejected(decode(d6, StyledTagSum))
  assert e6.kind == invalidValue and e6.path == "/wrong~1key~0" and d6.skipped == 0

# ---------------------------------------------------------------------------
# A80: Key-based untagged selection with shared id, keyed branches + aliases,
# one explicit empty fallback arm; conflict -> invalidValue on SECOND key
# (both orders, alias spelling, escaped path); corrupted known value ->
# fails on that key, NEVER selects empty fallback; shared fields do NOT select.
# ---------------------------------------------------------------------------
type
  Event {.serde(untagged).} = object
    id: int
    case
    of Click:
      x {.aliases("pos/x~").}: int
      y {.defaultValue: 0.}: int
    of Resize:
      width {.aliases("w/a~").}: int
    of Idle:
      discard

  StrictNoFallback {.serde(untagged).} = object
    id: int
    case
    of Left: left: int
    of Right: right: int

proc testA80() =
  # Shared id + keyed branch via alias + optional sibling
  var d1 = VarReader(keys: @["id", "pos/x~"], vals: @[vInt(1), vInt(42)])
  let r1 = must(decode(d1, Event))
  case r1
  of Click(x, y): assert r1.id == 1 and x == 42 and y == 0
  else: assert false

  # Shared id alone selects explicit empty fallback
  var d2 = VarReader(keys: @["id"], vals: @[vInt(7)])
  let r2 = must(decode(d2, Event))
  case r2
  of Idle(): assert r2.id == 7
  else: assert false

  # Shared id alone with NO empty fallback -> invalidValue at root ""
  var d3 = VarReader(keys: @["id"], vals: @[vInt(7)])
  let e3 = rejected(decode(d3, StrictNoFallback))
  assert e3.kind == invalidValue and e3.path == ""

  # Conflict between branches: Click key then Resize alias -> invalidValue on SECOND key (/w~1a~0)
  var d4 = VarReader(keys: @["id", "x", "w/a~"], vals: @[vInt(1), vInt(10), vInt(20)])
  let e4 = rejected(decode(d4, Event))
  assert e4.kind == invalidValue and e4.path == "/w~1a~0"

  # Conflict reverse order: Resize key then Click alias -> invalidValue on SECOND key (/pos~1x~0)
  var d5 = VarReader(keys: @["width", "pos/x~"], vals: @[vInt(20), vInt(10)])
  let e5 = rejected(decode(d5, Event))
  assert e5.kind == invalidValue and e5.path == "/pos~1x~0"

  # Conflict also verified via MatchedFields
  var d5m = MatchedVarReader(inner: VarReader(keys: @["width", "pos/x~"], vals: @[vInt(20), vInt(10)]))
  let e5m = rejected(decode(d5m, Event))
  assert e5m.kind == invalidValue and e5m.path == "/pos~1x~0"

  # Same-branch duplicate key -> duplicateField on second spelling (NOT branch conflict)
  var d6 = VarReader(keys: @["x", "pos/x~"], vals: @[vInt(10), vInt(11)])
  let e6 = rejected(decode(d6, Event))
  assert e6.kind == duplicateField and e6.path == "/pos~1x~0"

  # Corrupted known value on Click -> wrongType on /pos~1x~0 (NEVER falls back to Idle!)
  var d7 = VarReader(keys: @["id", "pos/x~"], vals: @[vInt(1), vStr("bad")])
  let e7 = rejected(decode(d7, Event))
  assert e7.kind == wrongType and e7.path == "/pos~1x~0"

# ---------------------------------------------------------------------------
# A63 & A81 positive controls:
# - Required bare Opt[T] (no default, no omitNone) IS a valid untagged anchor,
#   even when explicit null is sent!
# - Required key + separate omitNone field (direct AND inside flatten) IS valid!
# - Explicit ordinal enum untagged selector works cleanly!
# ---------------------------------------------------------------------------
type
  OptAnchor {.serde(untagged).} = object
    case
    of Nullable: value: Opt[int]
    of Empty: discard

  ReqWithOmit {.serde(flattenable).} = object
    code: int
    note {.omitNone.}: Opt[string]

  A63Control {.serde(untagged).} = object
    case
    of Direct:
      id: int
      label {.omitNone.}: Opt[string]
    of Flattened:
      item {.flatten.}: ReqWithOmit
    of Empty:
      discard

  Mode = enum
    mAlpha, mBeta, mNone

  ExplicitEnumUntagged {.serde.} = object
    case mode {.untagged.}: Mode
    of mAlpha: alpha: int
    of mBeta: beta: Opt[string]
    of mNone: discard

proc testA63AndA81Controls() =
  # Bare required Opt[int] with explicit null selects Nullable(none), NOT Empty!
  var dNull = VarReader(keys: @["value"], vals: @[vNull()])
  let rNull = must(decode(dNull, OptAnchor))
  case rNull
  of Nullable(v): assert v.isNone
  of Empty(): assert false

  var dSome = VarReader(keys: @["value"], vals: @[vInt(9)])
  let rSome = must(decode(dSome, OptAnchor))
  case rSome
  of Nullable(v): assert v.isSome and v.get(0) == 9
  of Empty(): assert false

  var dEmpty = VarReader()
  case must(decode(dEmpty, OptAnchor))
  of Empty(): discard
  of Nullable(): assert false

  # Writing Nullable(none) preserves key with null so it roundtrips unambiguously
  var wNull = VarWriter()
  assert must(encode(wNull, OptAnchor.Nullable(value: none[int]()))) == @["value"]
  assert wNull.vals.len == 1 and wNull.vals[0].kind == vkNull

  # A63 control: direct & flattened required anchor + omitNone sibling
  var wDir = VarWriter()
  assert must(encode(wDir, A63Control.Direct(id: 5, label: none[string]()))) == @["id"]
  var dDir = VarReader(keys: @["id"], vals: @[vInt(5)])
  case must(decode(dDir, A63Control))
  of Direct(id, label): assert id == 5 and label.isNone
  else: assert false

  var wFlat = VarWriter()
  assert must(encode(wFlat, A63Control.Flattened(item: ReqWithOmit(code: 8, note: none[string]())))) == @["code"]
  var dFlat = VarReader(keys: @["code"], vals: @[vInt(8)])
  case must(decode(dFlat, A63Control))
  of Flattened(item): assert item.code == 8 and item.note.isNone
  else: assert false

  # Conflict between Direct omitNone sibling and Flattened required key -> invalidValue on 2nd key
  var dConf = VarReader(keys: @["label", "code"], vals: @[vStr("hi"), vInt(8)])
  let eConf = rejected(decode(dConf, A63Control))
  assert eConf.kind == invalidValue and eConf.path == "/code"

  # Explicit ordinal enum untagged selector with bare Opt[string] anchor
  var dBeta = VarReader(keys: @["beta"], vals: @[vNull()])
  let rBeta = must(decode(dBeta, ExplicitEnumUntagged))
  assert rBeta.mode == mBeta and rBeta.beta.isNone

  var dNone = VarReader()
  assert must(decode(dNone, ExplicitEnumUntagged)).mode == mNone

  var dEnumConf = VarReader(keys: @["beta", "alpha"], vals: @[vNull(), vInt(1)])
  let eEnumConf = rejected(decode(dEnumConf, ExplicitEnumUntagged))
  assert eEnumConf.kind == invalidValue and eEnumConf.path == "/alpha"

testA78()
testA79()
testA80()
testA63AndA81Controls()
