## S23 integration (A73, A74, A76) across JSON buffer, JSON stream, and MessagePack.
import checkcalls
import std/[assertions, opt, streams]
import sersir, sersir_json, sersir_json/io, sersir_msgpack
import s23time, s23unix, s23iso

type
  Event {.serde.} = object
    createdAt {.with(UnixSeconds).}: DateTime
    updatedAt {.with(IsoText).}: DateTime

  UserWire {.serde.} = object
    name: string
    age: int
  User {.serde(via(UserWire)).} = object
    fullName: string
    years: int

  UserId = distinct int
  Order {.serde.} = object
    userId {.aliases("id"), via(int).}: UserId
    qty: int

  Chain {.serde(transparent).} = ref object
    next: Opt[Chain]

func toWire(u: User; w: typedesc[UserWire]): UserWire = UserWire(name: u.fullName, age: u.years)
proc fromWire(w: sink UserWire; t: typedesc[User]): User {.raises: SerdeFailure.} =
  if w.age < 0: reject(invalidValue, "negative age")
  User(fullName: w.name, years: w.age)

proc toWire(id: UserId; w: typedesc[int]): int {.raises: SerdeFailure.} =
  if int(id) <= 0: reject(invalidValue, "expected positive id")
  int(id)
proc fromWire(raw: int; t: typedesc[UserId]): UserId {.raises: SerdeFailure.} =
  if raw <= 0: reject(invalidValue, "expected positive id")
  UserId(raw)

# A73: independent JSON and MessagePack literals -> int for UnixSeconds, string for IsoText.
block a73CrossFormat:
  let json = """{"createdAt":1700000000,"updatedAt":"2026-12-25T00:00:00Z"}"""
  let evBuf = must(fromJson(json, Event))
  let evStr = must(readJson(newStringStream(json), Event))
  assert evBuf.createdAt.unix == 1700000000 and evBuf.updatedAt.iso == "2026-12-25T00:00:00Z"
  assert evStr.createdAt.unix == 1700000000 and evStr.updatedAt.iso == "2026-12-25T00:00:00Z"
  assert must(toJson(evBuf)) == json
  let mpBytes = must(toMsgPack(evBuf))
  let evMp = must(fromMsgPack(mpBytes, Event))
  assert evMp.createdAt.unix == 1700000000 and evMp.updatedAt.iso == "2026-12-25T00:00:00Z"

# A74: via(UserWire) on model + via(int) on distinct UserId rejecting negative at /0/id via alias.
block a74CrossFormat:
  let uJson = """{"name":"Ada","age":36}"""
  let u = must(fromJson(uJson, User))
  assert u.fullName == "Ada" and u.years == 36
  assert must(toJson(u)) == uJson
  let uMp = must(fromMsgPack(must(toMsgPack(u)), User))
  assert uMp.fullName == "Ada" and uMp.years == 36

  let badJson = """[{"id":-7,"qty":2}]"""
  let eBuf = rejected(fromJson(badJson, seq[Order]))
  assert eBuf.kind == invalidValue and eBuf.path == "/0/id"
  let eStr = rejected(readJson(newStringStream(badJson), seq[Order]))
  assert eStr.kind == invalidValue and eStr.path == "/0/id"
  # Independent MessagePack: fixarray(1), fixmap(2), "id": -7 (0xf9), "qty": 2.
  let badMp = [0x91'u8, 0x82, 0xa2, byte('i'), byte('d'), 0xf9, 0xa3, byte('q'), byte('t'), byte('y'), 2]
  let eMp = rejected(fromMsgPack(badMp, seq[Order]))
  assert eMp.kind == invalidValue and eMp.path == "/0/id"

# A76: JSON and MessagePack reject non-progressing transparent->Opt[Chain]->Chain immediately
# with unsupportedValue (never relying on maxDepth), while null/nil yields none.
block a76JsonMsgPack:
  assert must(fromJson("null", Chain)).next.isNone
  assert must(readJson(newStringStream("null"), Chain)).next.isNone
  assert must(fromMsgPack([0xc0'u8], Chain)).next.isNone

  let lim = DecodeLimits(maxDepth: 64)
  assert rejected(fromJson("1", Chain, lim)).kind == unsupportedValue
  assert rejected(readJson(newStringStream("1"), Chain, lim)).kind == unsupportedValue
  assert rejected(fromMsgPack([1'u8], Chain, lim)).kind == unsupportedValue
