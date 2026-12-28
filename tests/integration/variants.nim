## Independent JSON (buffer + 1-byte stream) and MessagePack wire vectors for S28
## (A63, A78, A79, A80, A81): external, internal, adjacent, untagged sums,
## shared fields before/after case, mixed native + explicit case, error paths.
import std/[assertions, opt, streams]
import sersir, sersir_json, sersir_json/io, sersir_msgpack, checkcalls

type
  ExtShape {.serde(renameAll(CamelCase)).} = object
    header: int
    case
    of Circle: radius: int
    of Point: discard
    footer: int

  IntShape {.serde(tag("type"), renameAll(CamelCase)).} = object
    header: int
    case
    of Circle: radius: int
    of Point: discard
    footer: int

  AdjShape {.serde(tag("type"), content("data"), renameAll(CamelCase)).} = object
    header: int
    case
    of Circle: radius: int
    of Point: discard
    footer: int

  Event {.serde(untagged).} = object
    id: int
    case
    of Click:
      x {.aliases("pos/x~").}: int
      note {.omitNone.}: Opt[string]
    of Resize:
      width {.aliases("w/a~").}: int
    of Nullable:
      optVal: Opt[int]
    of Idle:
      discard

  MixedShape {.serde(tag("type"), renameAll(CamelCase)).} = object
    header: int
    case
    of Circle: radius: int
    of Point: discard
    case bordered: bool
    of true: stroke: int
    else: discard
    footer: int

template readStream(text: string; T: untyped): untyped {.untyped.} =
  readJson(newStringStream(text), T)

# A78: External, internal, adjacent with shared fields before & after case
let extCircleJson = """{"circle":{"header":1,"radius":10,"footer":2}}"""
let extPointJson = """{"point":{"header":3,"footer":4}}"""
assert must(toJson(ExtShape.Circle(header: 1, radius: 10, footer: 2))) == extCircleJson
assert must(toJson(ExtShape.Point(header: 3, footer: 4))) == extPointJson
let extMp = must(toMsgPack(ExtShape.Circle(header: 1, radius: 10, footer: 2)))
assert must(toJson(must(fromMsgPack(extMp, ExtShape)))) == extCircleJson
assert must(toMsgPack(must(fromJson(extCircleJson, ExtShape)))) == extMp
assert must(toMsgPack(must(readStream(extCircleJson, ExtShape)))) == extMp

let intCircleJson = """{"type":"circle","header":1,"radius":10,"footer":2}"""
let intPointJson = """{"type":"point","header":3,"footer":4}"""
assert must(toJson(IntShape.Circle(header: 1, radius: 10, footer: 2))) == intCircleJson
assert must(toJson(IntShape.Point(header: 3, footer: 4))) == intPointJson
let intMp = must(toMsgPack(IntShape.Circle(header: 1, radius: 10, footer: 2)))
assert must(toJson(must(fromMsgPack(intMp, IntShape)))) == intCircleJson
assert must(toMsgPack(must(fromJson("""{"type":"circle","footer":2,"radius":10,"header":1}""", IntShape)))) == intMp

let adjCircleJson = """{"type":"circle","data":{"header":1,"radius":10,"footer":2}}"""
let adjPointJson = """{"type":"point","data":{"header":3,"footer":4}}"""
assert must(toJson(AdjShape.Circle(header: 1, radius: 10, footer: 2))) == adjCircleJson
assert must(toJson(AdjShape.Point(header: 3, footer: 4))) == adjPointJson
let adjMp = must(toMsgPack(AdjShape.Circle(header: 1, radius: 10, footer: 2)))
assert must(toJson(must(fromMsgPack(adjMp, AdjShape)))) == adjCircleJson
assert must(toMsgPack(must(fromJson(adjCircleJson, AdjShape)))) == adjMp

# A78: Mixed native + explicit case with shared field before native case
let mixJson = """{"type":"circle","header":1,"radius":10,"bordered":true,"stroke":3,"footer":2}"""
let mixVal = MixedShape.Circle(header: 1, radius: 10, bordered: true, stroke: 3, footer: 2)
assert must(toJson(mixVal)) == mixJson
let mixMp = must(toMsgPack(mixVal))
assert must(toJson(must(fromMsgPack(mixMp, MixedShape)))) == mixJson
assert must(toMsgPack(must(fromJson(mixJson, MixedShape)))) == mixMp

# A79: Tag not first, duplicate tag, wrong adjacent payload key, unknown tag (JSON + MP)
block:
  let e1 = rejected(fromJson("""{"radius":10,"type":"circle","header":1,"footer":2}""", IntShape))
  assert e1.kind == invalidValue and e1.path == "/radius"
  let e2 = rejected(fromJson("""{"type":"unknown","header":1,"footer":2}""", IntShape))
  assert e2.kind == invalidValue and e2.path == "/type"
  let e3 = rejected(fromJson("""{"type":"point","header":1,"footer":2,"type":"point"}""", IntShape))
  assert e3.kind == duplicateField and e3.path == "/type"
  let e4 = rejected(fromJson("""{"type":"point","wrong":{"header":1,"footer":2}}""", AdjShape))
  assert e4.kind == invalidValue and e4.path == "/wrong"
  let e5 = rejected(readStream("""{"type":"point","wrong":{"header":1,"footer":2}}""", AdjShape))
  assert e5.kind == invalidValue and e5.path == "/wrong"
  let e6 = rejected(fromJson("""{"type":"point","type":"point"}""", AdjShape))
  assert e6.kind == duplicateField and e6.path == "/type"
  # Independent MessagePack map: {"type":"point","wrong":{}}
  let mpWrongPayload = [0x82'u8, 0xa4, 116, 121, 112, 101, 0xa5, 112, 111, 105, 110, 116,
                        0xa5, 119, 114, 111, 110, 103, 0x80]
  let e7 = rejected(fromMsgPack(mpWrongPayload, AdjShape))
  assert e7.kind == invalidValue and e7.path == "/wrong"

# A80, A63, A81: Untagged with shared id, omitNone sibling, bare Opt anchor, conflict path on 2nd key
block:
  assert must(toJson(Event.Click(id: 1, x: 5, note: none[string]()))) == """{"id":1,"x":5}"""
  assert must(toJson(Event.Nullable(id: 2, optVal: none[int]()))) == """{"id":2,"optVal":null}"""
  let decNull = must(fromJson("""{"id":2,"optVal":null}""", Event))
  case decNull
  of Nullable(v): assert decNull.id == 2 and v.isNone
  else: assert false

  let decIdle = must(fromJson("""{"id":9}""", Event))
  case decIdle
  of Idle(): assert decIdle.id == 9
  else: assert false

  # Conflict in both orders -> invalidValue on 2nd conflicting key
  let ec1 = rejected(fromJson("""{"id":1,"x":5,"w/a~":10}""", Event))
  assert ec1.kind == invalidValue and ec1.path == "/w~1a~0"
  let ec2 = rejected(fromJson("""{"id":1,"width":10,"pos/x~":5}""", Event))
  assert ec2.kind == invalidValue and ec2.path == "/pos~1x~0"

  # Corrupted known branch value -> wrongType on that key, NOT Idle fallback
  let ebad = rejected(fromJson("""{"id":1,"pos/x~":"oops"}""", Event))
  assert ebad.kind == wrongType and ebad.path == "/pos~1x~0"

  # Independent MessagePack conflict: {"id":1,"x":5,"width":10}
  let mpConf = [0x83'u8, 0xa2, 105, 100, 1, 0xa1, 120, 5, 0xa5, 119, 105, 100, 116, 104, 10]
  let ecMp = rejected(fromMsgPack(mpConf, Event))
  assert ecMp.kind == invalidValue and ecMp.path == "/width"

# R1 & R4 integration checks across JSON (buf + stream) and MessagePack.
proc r1NonNegative(x: int) {.raises: SerdeFailure.} =
  if x < 0: reject(invalidValue, "negative value")

type
  R1IntFlag = enum
    off, on
  R1IntRow {.deserialize.} = object
    ignored {.skipDeserializing, defaultValue: -1, validate(r1NonNegative).}: int
    active {.validate(r1NonNegative).}: int
    case a: R1IntFlag
    of on: x {.validate(r1NonNegative).}: int
    else: discard
    case b: R1IntFlag
    of on: y: int
    else: discard
    case c: R1IntFlag
    of on: z: int
    else: discard

  R4IntPart {.serde(flattenable).} = object
    case flag9: bool
    of true: v9: int
    else: discard

  R4IntRow {.serde.} = object
    case flag0: bool
    of true: v0: int
    else: discard
    case flag1: bool
    of true: v1: int
    else: discard
    case flag2: bool
    of true: v2: int
    else: discard
    case needed: bool
    of true: field9 {.flatten.}: R4IntPart
    else: discard

block:
  # R1: skipDeserializing defaultValue(-1) with validate must pass under shared strategy.
  let okJson = """{"active":3,"a":"off","b":"off","c":"off"}"""
  let jv = must(fromJson(okJson, R1IntRow))
  assert jv.ignored == -1 and jv.active == 3
  let sv = must(readStream(okJson, R1IntRow))
  assert sv.ignored == -1 and sv.active == 3
  # Independent MessagePack map: {"active":3,"a":"off","b":"off","c":"off"}
  let mpOk = [0x84'u8, 0xa6, 97, 99, 116, 105, 118, 101, 3,
              0xa1, 97, 0xa3, 111, 102, 102,
              0xa1, 98, 0xa3, 111, 102, 102,
              0xa1, 99, 0xa3, 111, 102, 102]
  let mv = must(fromMsgPack(mpOk, R1IntRow))
  assert mv.ignored == -1 and mv.active == 3

  let badActive = rejected(fromJson("""{"active":3,"a":"on","x":-4,"b":"off","c":"off"}""", R1IntRow))
  assert badActive.kind == invalidValue and badActive.path == "/x"

  # R4: dependent flattened child roundtrip across JSON buf/stream and MessagePack.
  let depVal = R4IntRow(flag0: true, v0: 1, flag1: false, flag2: true, v2: 2, needed: true,
                        field9: R4IntPart(flag9: true, v9: 9))
  let depJson = must(toJson(depVal))
  let depFromJ = must(fromJson(depJson, R4IntRow))
  assert depFromJ.flag0 and depFromJ.v0 == 1 and depFromJ.needed and depFromJ.field9.flag9 and depFromJ.field9.v9 == 9
  let depFromS = must(readStream(depJson, R4IntRow))
  assert depFromS.needed and depFromS.field9.flag9 and depFromS.field9.v9 == 9
  let depMp = must(toMsgPack(depVal))
  let depFromMp = must(fromMsgPack(depMp, R4IntRow))
  assert depFromMp.needed and depFromMp.field9.flag9 and depFromMp.field9.v9 == 9
  let depBad = rejected(fromJson("""{"flag0":false,"flag1":false,"flag2":false,"needed":false,"flag9":false}""",
      R4IntRow))
  assert depBad.kind == invalidValue and depBad.path == "/flag9"


# PR #24 audit #2, #5, #6 integration checks (JSON buf/stream + MessagePack).
var p24ValCalls {.threadvar.}: int
var p24ToWireCalls {.threadvar.}: int
var p24CodecCalls {.threadvar.}: int

proc checkP24ViaRef(x: P24ViaRef) {.raises: SerdeFailure.}
proc checkP24WithRef(x: P24WithRef) {.raises: SerdeFailure.}

type
  P24Tag = object
  P24ViaRef {.serde(via(int), validate(checkP24ViaRef)).} = ref object
    n: int
  P24WithRef {.serde(with(P24Tag), validate(checkP24WithRef)).} = ref object
    n: int
  P24Holder {.serde.} = object
    user: P24ViaRef
    child: P24WithRef

proc checkP24ViaRef(x: P24ViaRef) {.raises: SerdeFailure.} =
  inc p24ValCalls
  if cast[pointer](x) == nil: reject(invalidValue, "nil")

proc checkP24WithRef(x: P24WithRef) {.raises: SerdeFailure.} =
  inc p24ValCalls
  if cast[pointer](x) == nil: reject(invalidValue, "nil")

proc toWire*(x: P24ViaRef; t: typedesc[int]): int =
  inc p24ToWireCalls
  result = x.n

proc fromWire*(w: int; t: typedesc[P24ViaRef]): P24ViaRef =
  P24ViaRef(n: w)

proc serialize*[S: Serializer](s: var S; x: P24WithRef; c: typedesc[P24Tag]) {.raises: SerdeFailure.} =
  inc p24CodecCalls
  serialize(s, x.n)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[P24WithRef]; c: typedesc[P24Tag]): P24WithRef {.
    raises: SerdeFailure.} =
  P24WithRef(n: deserialize(d, int))

type
  P24OrdStrict {.serde(denyUnknownFields).} = object
    case outer: bool
    of true:
      case kind {.untagged.}: bool
      of true: a: int
      of false: b: int
    of false:
      other: int

  P24UntaggedPart {.serde(flattenable).} = object
    case kind {.untagged.}: bool
    of true: a: int
    of false: b: int

  Target* {.serde(flattenable, untagged).} = object
    case
    of ById: id*: int
    of ByName: name*: string

  Destination* {.serde.} = object
    case
    of Local: path*: string
    of Remote: target* {.flatten.}: Target

  P24FlatStrict {.serde(denyUnknownFields).} = object
    case outer: bool
    of true: part {.flatten.}: P24UntaggedPart
    of false: other: int

  P24WriteOnlyTag {.serialize(tag("kind")).} = object
    case
    of Alpha:
      kind {.renameSerialize("other").}: int
    of Beta:
      v: int

  P24ReadOnlyTag {.deserialize(tag("kind")).} = object
    case
    of Alpha:
      kind {.renameDeserialize("other").}: int
    of Beta:
      v: int

block p24AuditIntegration:
  # #2: nil ref object with via/with fails at /user & /child with 0 validator/converter/codec calls.
  let nilVia = cast[P24ViaRef](nil)
  let nilWith = cast[P24WithRef](nil)
  p24ValCalls = 0
  p24ToWireCalls = 0
  p24CodecCalls = 0
  let eJ1 = rejected(toJson(P24Holder(user: nilVia, child: P24WithRef(n: 1))))
  assert eJ1.kind == invalidValue and eJ1.path == "/user"
  assert p24ValCalls == 0 and p24ToWireCalls == 0 and p24CodecCalls == 0

  let eM1 = rejected(toMsgPack(P24Holder(user: nilVia, child: P24WithRef(n: 1))))
  assert eM1.kind == invalidValue and eM1.path == "/user"
  assert p24ValCalls == 0 and p24ToWireCalls == 0 and p24CodecCalls == 0

  let eJ2 = rejected(toJson(P24Holder(user: P24ViaRef(n: 2), child: nilWith)))
  assert eJ2.kind == invalidValue and eJ2.path == "/child"
  assert p24ValCalls == 1 and p24ToWireCalls == 1 and p24CodecCalls == 0

  p24ValCalls = 0
  p24ToWireCalls = 0
  p24CodecCalls = 0
  let eM2 = rejected(toMsgPack(P24Holder(user: P24ViaRef(n: 2), child: nilWith)))
  assert eM2.kind == invalidValue and eM2.path == "/child"
  assert p24ValCalls == 1 and p24ToWireCalls == 1 and p24CodecCalls == 0

  # #5: inactive untagged discriminator key rejected with invalidValue at /kind (JSON buf/stream + MP).
  let badInactive = """{"outer":false,"other":1,"kind":true}"""
  let eOrdJ = rejected(fromJson(badInactive, P24OrdStrict))
  assert eOrdJ.kind == invalidValue and eOrdJ.path == "/kind"
  let eOrdS = rejected(readStream(badInactive, P24OrdStrict))
  assert eOrdS.kind == invalidValue and eOrdS.path == "/kind"
  let eFlatJ = rejected(fromJson(badInactive, P24FlatStrict))
  assert eFlatJ.kind == invalidValue and eFlatJ.path == "/kind"
  let eFlatS = rejected(readStream(badInactive, P24FlatStrict))
  assert eFlatS.kind == invalidValue and eFlatS.path == "/kind"
  # Independent MessagePack map: {"outer":false,"other":1,"kind":true}
  let mpInactive = [0x83'u8, 0xa5, 111, 117, 116, 101, 114, 0xc2,
                    0xa5, 111, 116, 104, 101, 114, 1,
                    0xa4, 107, 105, 110, 100, 0xc3]
  let eOrdM = rejected(fromMsgPack(mpInactive, P24OrdStrict))
  assert eOrdM.kind == invalidValue and eOrdM.path == "/kind"
  let eFlatM = rejected(fromMsgPack(mpInactive, P24FlatStrict))
  assert eFlatM.kind == invalidValue and eFlatM.path == "/kind"

  # A selector inferred from a key is never itself a valid input key.
  let active = """{"outer":true,"a":1,"kind":false}"""
  let mpActive = [0x83'u8, 0xa5, 111, 117, 116, 101, 114, 0xc3,
                  0xa1, 97, 1, 0xa4, 107, 105, 110, 100, 0xc2]
  for err in [rejected(fromJson(active, P24OrdStrict)), rejected(readStream(active, P24FlatStrict)),
              rejected(fromMsgPack(mpActive, P24OrdStrict)), rejected(fromMsgPack(mpActive, P24FlatStrict))]:
    assert err.kind == invalidValue and err.path == "/kind"

  # An exported flattened payload is scoped to its enclosing native branch.
  let targetJson = """{"Remote":{"name":"alice"}}"""
  let targetBytes = @[0x81'u8, 0xa6, 82, 101, 109, 111, 116, 101, 0x81, 0xa4, 110, 97, 109, 101,
                      0xa5, 97, 108, 105, 99, 101]
  assert must(toJson(must(fromMsgPack(targetBytes, Destination)))) == targetJson
  assert must(toMsgPack(must(fromJson(targetJson, Destination)))) == targetBytes

  # #6: directional internal tag conflict checks only the active direction.
  assert must(toJson(P24WriteOnlyTag.Alpha(kind: 7))) == """{"kind":"Alpha","other":7}"""
  let mpTag = must(toMsgPack(P24WriteOnlyTag.Alpha(kind: 7)))
  let decJ = must(fromJson("""{"kind":"Alpha","other":7}""", P24ReadOnlyTag))
  case decJ
  of Alpha(k): assert k == 7
  else: assert false
  let decM = must(fromMsgPack(mpTag, P24ReadOnlyTag))
  case decM
  of Alpha(k): assert k == 7
  else: assert false


# R2 #1 & #2 integration checks (JSON + MessagePack):
# - field-level via(int), with(Tag), and transparent ref field nil checks (0 validator/converter/codec calls)
# - write-only parent flattening two paired children with colliding unused read aliases
var r2ValCalls {.threadvar.}: int
var r2ToWireCalls {.threadvar.}: int
var r2CodecCalls {.threadvar.}: int

type
  R2FieldTag = object
  R2User {.serde.} = ref object
    id: int
  R2UserAlias = R2User

proc checkR2User(x: R2User) {.raises: SerdeFailure.} =
  inc r2ValCalls
  if cast[pointer](x) == nil or x.id < 0: reject(invalidValue, "bad R2User")

proc toWire*(x: R2User; t: typedesc[int]): int =
  inc r2ToWireCalls
  result = x.id

proc fromWire*(w: int; t: typedesc[R2User]): R2User =
  R2User(id: w)

proc serialize*[S: Serializer](s: var S; x: R2User; c: typedesc[R2FieldTag]) {.raises: SerdeFailure.} =
  inc r2CodecCalls
  serialize(s, x.id)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[R2User]; c: typedesc[R2FieldTag]): R2User {.
    raises: SerdeFailure.} =
  R2User(id: deserialize(d, int))

type
  R2FieldParent {.serde.} = object
    user {.via(int), validate(checkR2User).}: R2User
    aliased {.with(R2FieldTag), validate(checkR2User).}: R2UserAlias
    maybe: Opt[R2User]

  R2Wrap {.serde(transparent).} = object
    inner {.validate(checkR2User).}: R2User

  R2WrapHolder {.serde.} = object
    wrap: R2Wrap

  R2Left {.serde(flattenable).} = object
    a {.aliases("legacy").}: int
  R2Right {.serde(flattenable).} = object
    b {.aliases("legacy").}: int
  R2WriteEnvelope {.serialize.} = object
    left {.flatten.}: R2Left
    right {.flatten.}: R2Right

block r2FieldNilAndFlattenIntegration:
  let nilU = cast[R2User](nil)
  let nilA = cast[R2UserAlias](nil)
  let u1 = R2User(id: 3)
  let u2 = R2User(id: 4)

  # Field-level via(int) nil -> invalidValue /user, 0 validator / 0 toWire calls (JSON & MP).
  r2ValCalls = 0
  r2ToWireCalls = 0
  r2CodecCalls = 0
  let ej1 = rejected(toJson(R2FieldParent(user: nilU, aliased: u2, maybe: none[R2User]())))
  assert ej1.kind == invalidValue and ej1.path == "/user"
  assert r2ValCalls == 0 and r2ToWireCalls == 0 and r2CodecCalls == 0

  let em1 = rejected(toMsgPack(R2FieldParent(user: nilU, aliased: u2, maybe: none[R2User]())))
  assert em1.kind == invalidValue and em1.path == "/user"
  assert r2ValCalls == 0 and r2ToWireCalls == 0 and r2CodecCalls == 0

  # Field-level with(R2FieldTag) nil -> invalidValue /aliased, 0 codec calls (JSON & MP).
  let ej2 = rejected(toJson(R2FieldParent(user: u1, aliased: nilA, maybe: none[R2User]())))
  assert ej2.kind == invalidValue and ej2.path == "/aliased"
  assert r2ValCalls == 1 and r2ToWireCalls == 1 and r2CodecCalls == 0

  r2ValCalls = 0
  r2ToWireCalls = 0
  r2CodecCalls = 0
  let em2 = rejected(toMsgPack(R2FieldParent(user: u1, aliased: nilA, maybe: none[R2User]())))
  assert em2.kind == invalidValue and em2.path == "/aliased"
  assert r2ValCalls == 1 and r2ToWireCalls == 1 and r2CodecCalls == 0

  # Transparent ref field nil -> invalidValue /wrap, 0 validator calls (JSON & MP).
  r2ValCalls = 0
  let ej3 = rejected(toJson(R2WrapHolder(wrap: R2Wrap(inner: nilU))))
  assert ej3.kind == invalidValue and ej3.path == "/wrap" and r2ValCalls == 0
  let em3 = rejected(toMsgPack(R2WrapHolder(wrap: R2Wrap(inner: nilU))))
  assert em3.kind == invalidValue and em3.path == "/wrap" and r2ValCalls == 0

  # Positive controls: Opt none -> null, some(nil) -> invalidValue /maybe.
  r2ValCalls = 0
  r2ToWireCalls = 0
  r2CodecCalls = 0
  assert must(toJson(R2FieldParent(user: u1, aliased: u2, maybe: none[R2User]()))) ==
      """{"user":3,"aliased":4,"maybe":null}"""
  assert r2ValCalls == 2 and r2ToWireCalls == 1 and r2CodecCalls == 1
  let ejOpt = rejected(toJson(R2FieldParent(user: u1, aliased: u2, maybe: some(nilU))))
  assert ejOpt.kind == invalidValue and ejOpt.path == "/maybe"

  # R2 #2: two paired flattenable children with colliding unused read aliases inside write-only parent.
  assert must(toJson(R2WriteEnvelope(left: R2Left(a: 1), right: R2Right(b: 2)))) == """{"a":1,"b":2}"""
  let mpEnv = must(toMsgPack(R2WriteEnvelope(left: R2Left(a: 1), right: R2Right(b: 2))))
  assert mpEnv == @[0x82'u8, 0xa1, 97, 1, 0xa1, 98, 2]
