## S23 positional integration (A73, A74, A76):
## Confirms Postcard's framedPresence actually advances cursor position on every
## readPresence call, permits finite transparent -> Opt[Chain] -> Chain, and
## validates with(C) & via(W) across all three adapters.
import checkcalls
import std/[assertions, opt]
import sersir, sersir_json, sersir_msgpack, sersir_postcard, sersir_postcard/reader
import s23time, s23unix, s23iso

type
  Chain {.serde(transparent).} = ref object
    next: Opt[Chain]
  Event {.serde.} = object
    createdAt {.with(UnixSeconds).}: DateTime
    updatedAt {.with(IsoText).}: DateTime
  UserWire {.serde.} = object
    name: string
    age: int
  User {.serde(via(UserWire)).} = object
    fullName: string
    years: int

func toWire(u: User; w: typedesc[UserWire]): UserWire = UserWire(name: u.fullName, age: u.years)
func fromWire(w: sink UserWire; t: typedesc[User]): User = User(fullName: w.name, years: w.age)

proc depth(c: Chain): int =
  case c.next
  of Some(child): result = 1 + depth(child)
  of None(): result = 0

# 1. A76: Directly confirm Postcard's readPresence consumes a real 1-byte flag on both 0 and 1.
block postcardFramedPresenceAdvances:
  var r0 = reader([0'u8])
  assert r0.position == 0
  assert not must(r0.readPresence())
  assert r0.position == 1

  var r1 = reader([1'u8, 0])
  assert r1.position == 0
  assert must(r1.readPresence())
  assert r1.position == 1
  assert not must(r1.readPresence())
  assert r1.position == 2

# 2. A76: Finite transparent -> Opt[Chain] -> Chain succeeds on Postcard and fails cleanly on truncation.
block postcardFiniteChain:
  let c0 = must(fromPostcard([0'u8], Chain))
  assert depth(c0) == 0 and must(toPostcard(c0)) == @[0'u8]

  let c1 = must(fromPostcard([1'u8, 0], Chain))
  assert depth(c1) == 1 and must(toPostcard(c1)) == @[1'u8, 0]

  let c3 = must(fromPostcard([1'u8, 1, 1, 0], Chain))
  assert depth(c3) == 3 and must(toPostcard(c3)) == @[1'u8, 1, 1, 0]

  # Truncated chain stops cleanly with invalidSyntax (no infinite recursion).
  assert rejected(fromPostcard([1'u8, 1], Chain)).kind == invalidSyntax

# 3. A73 & A74 across all three formats (JSON, MessagePack, Postcard).
block threeFormatWithAndVia:
  let ev = Event(createdAt: DateTime(unix: 42, iso: "u:42"), updatedAt: DateTime(unix: 4, iso: "2026"))
  let pc = must(toPostcard(ev))
  let evPc = must(fromPostcard(pc, Event))
  assert evPc.createdAt.unix == 42 and evPc.updatedAt.iso == "2026"
  assert must(toJson(evPc)) == """{"createdAt":42,"updatedAt":"2026"}"""
  let evMp = must(fromMsgPack(must(toMsgPack(evPc)), Event))
  assert evMp.createdAt.unix == 42 and evMp.updatedAt.iso == "2026"

  let u = User(fullName: "Lin", years: 29)
  let uPc = must(fromPostcard(must(toPostcard(u)), User))
  assert uPc.fullName == "Lin" and uPc.years == 29
  assert must(toJson(uPc)) == """{"name":"Lin","age":29}"""


# 4. PR #24 audit #2: nil ref object with via(int) and with(Tag) on Postcard (0 validator/converter/codec calls).
var pcValCalls {.threadvar.}: int
var pcToWireCalls {.threadvar.}: int
var pcCodecCalls {.threadvar.}: int

proc checkPcVia(x: PcViaRef) {.raises: SerdeFailure.}
proc checkPcWith(x: PcWithRef) {.raises: SerdeFailure.}

type
  PcTag = object
  PcViaRef {.serde(via(int), validate(checkPcVia)).} = ref object
    n: int
  PcWithRef {.serde(with(PcTag), validate(checkPcWith)).} = ref object
    n: int
  PcHolder {.serde.} = object
    user: PcViaRef
    child: PcWithRef

proc checkPcVia(x: PcViaRef) {.raises: SerdeFailure.} =
  inc pcValCalls
  if cast[pointer](x) == nil: reject(invalidValue, "nil")

proc checkPcWith(x: PcWithRef) {.raises: SerdeFailure.} =
  inc pcValCalls
  if cast[pointer](x) == nil: reject(invalidValue, "nil")

proc toWire*(x: PcViaRef; t: typedesc[int]): int =
  inc pcToWireCalls
  result = x.n

proc fromWire*(w: int; t: typedesc[PcViaRef]): PcViaRef =
  PcViaRef(n: w)

proc serialize*[S: Serializer](s: var S; x: PcWithRef; c: typedesc[PcTag]) {.raises: SerdeFailure.} =
  inc pcCodecCalls
  serialize(s, x.n)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[PcWithRef]; c: typedesc[PcTag]): PcWithRef {.
    raises: SerdeFailure.} =
  PcWithRef(n: deserialize(d, int))

block postcardNilRefViaWith:
  let nilVia = cast[PcViaRef](nil)
  let nilWith = cast[PcWithRef](nil)
  pcValCalls = 0
  pcToWireCalls = 0
  pcCodecCalls = 0
  let e1 = rejected(toPostcard(PcHolder(user: nilVia, child: PcWithRef(n: 1))))
  assert e1.kind == invalidValue and e1.path == "/user"
  assert pcValCalls == 0 and pcToWireCalls == 0 and pcCodecCalls == 0

  let e2 = rejected(toPostcard(PcHolder(user: PcViaRef(n: 5), child: nilWith)))
  assert e2.kind == invalidValue and e2.path == "/child"
  assert pcValCalls == 1 and pcToWireCalls == 1 and pcCodecCalls == 0

  pcValCalls = 0
  pcToWireCalls = 0
  pcCodecCalls = 0
  let raw = must(toPostcard(PcHolder(user: PcViaRef(n: 5), child: PcWithRef(n: 9))))
  assert pcValCalls == 2 and pcToWireCalls == 1 and pcCodecCalls == 1
  let back = must(fromPostcard(raw, PcHolder))
  assert back.user.n == 5 and back.child.n == 9
  assert pcValCalls == 4 and pcToWireCalls == 1 and pcCodecCalls == 1


# 5. R2 #1: field-level via(int), with(Tag), and transparent ref field nil checks on Postcard.
var pcFValCalls {.threadvar.}: int
var pcFToWireCalls {.threadvar.}: int
var pcFCodecCalls {.threadvar.}: int

type
  PcFieldTag = object
  PcFieldUser {.serde.} = ref object
    id: int
  PcFieldUserAlias = PcFieldUser

proc checkPcFieldUser(x: PcFieldUser) {.raises: SerdeFailure.} =
  inc pcFValCalls
  if cast[pointer](x) == nil or x.id < 0: reject(invalidValue, "bad PcFieldUser")

proc toWire*(x: PcFieldUser; t: typedesc[int]): int =
  inc pcFToWireCalls
  result = x.id

proc fromWire*(w: int; t: typedesc[PcFieldUser]): PcFieldUser =
  PcFieldUser(id: w)

proc serialize*[S: Serializer](s: var S; x: PcFieldUser; c: typedesc[PcFieldTag]) {.raises: SerdeFailure.} =
  inc pcFCodecCalls
  serialize(s, x.id)

proc deserialize*[D: Deserializer](d: var D; t: typedesc[PcFieldUser]; c: typedesc[PcFieldTag]): PcFieldUser {.
    raises: SerdeFailure.} =
  PcFieldUser(id: deserialize(d, int))

type
  PcFieldParent {.serde.} = object
    user {.via(int), validate(checkPcFieldUser).}: PcFieldUser
    aliased {.with(PcFieldTag), validate(checkPcFieldUser).}: PcFieldUserAlias
    maybe: Opt[PcFieldUser]

  PcFieldWrap {.serde(transparent).} = object
    inner {.validate(checkPcFieldUser).}: PcFieldUser

  PcFieldWrapHolder {.serde.} = object
    wrap: PcFieldWrap

block postcardFieldNilRef:
  let nilU = cast[PcFieldUser](nil)
  let nilA = cast[PcFieldUserAlias](nil)
  let u1 = PcFieldUser(id: 6)
  let u2 = PcFieldUser(id: 7)

  pcFValCalls = 0
  pcFToWireCalls = 0
  pcFCodecCalls = 0
  let e1 = rejected(toPostcard(PcFieldParent(user: nilU, aliased: u2, maybe: none[PcFieldUser]())))
  assert e1.kind == invalidValue and e1.path == "/user"
  assert pcFValCalls == 0 and pcFToWireCalls == 0 and pcFCodecCalls == 0

  let e2 = rejected(toPostcard(PcFieldParent(user: u1, aliased: nilA, maybe: none[PcFieldUser]())))
  assert e2.kind == invalidValue and e2.path == "/aliased"
  assert pcFValCalls == 1 and pcFToWireCalls == 1 and pcFCodecCalls == 0

  pcFValCalls = 0
  let e3 = rejected(toPostcard(PcFieldWrapHolder(wrap: PcFieldWrap(inner: nilU))))
  assert e3.kind == invalidValue and e3.path == "/wrap" and pcFValCalls == 0

  pcFValCalls = 0
  pcFToWireCalls = 0
  pcFCodecCalls = 0
  let raw = must(toPostcard(PcFieldParent(user: u1, aliased: u2, maybe: none[PcFieldUser]())))
  assert pcFValCalls == 2 and pcFToWireCalls == 1 and pcFCodecCalls == 1
  let back = must(fromPostcard(raw, PcFieldParent))
  assert back.user.id == 6 and back.aliased.id == 7 and back.maybe.isNone
  let eOpt = rejected(toPostcard(PcFieldParent(user: u1, aliased: u2, maybe: some(nilU))))
  assert eOpt.kind == invalidValue and eOpt.path == "/maybe"
