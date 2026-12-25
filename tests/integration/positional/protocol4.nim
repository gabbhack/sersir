## Protocol 4 cross-format integration check (S22 / A85 / §18 / §26).
## Independent wire vectors for JSON, MessagePack, and Postcard:
## nested record with manual scalar codec (`D: Deserializer`), external native
## sum, `Table[string, int]`, and `seq[Table[string, int]]`.
import std/[assertions, tables]
import sersir, sersir/maps, sersir_json, sersir_msgpack, sersir_postcard, checkcalls

type
  KeyId* = distinct int
  Row* {.serde.} = object
    key*: KeyId
  Envelope* {.serde.} = object
    row*: Row
  Choice* {.serde.} = object
    case
    of Empty: discard
    of One: id*: KeyId

proc serialize*[S: Serializer](s: var S; x: KeyId) {.raises: SerdeFailure.} =
  serialize(s, int(x))

proc deserialize*[D: Deserializer](d: var D; t: typedesc[KeyId]): KeyId {.raises: SerdeFailure.} =
  KeyId(deserialize(d, int))

# Independent vectors from §26: JSON, MessagePack, Postcard.
const
  JsonEnv = """{"row":{"key":7}}"""
  MpEnv = [0x81'u8, 0xa3, 0x72, 0x6f, 0x77, 0x81, 0xa3, 0x6b, 0x65, 0x79, 0x07]
  PostEnv = [0x01'u8, 0x01, 0x0e]

let je = must(fromJson(JsonEnv, Envelope))
let me = must(fromMsgPack(MpEnv, Envelope))
let pe = must(fromPostcard(PostEnv, Envelope))
assert int(je.row.key) == 7 and int(me.row.key) == 7 and int(pe.row.key) == 7
assert must(toJson(pe)) == JsonEnv
assert must(toMsgPack(je)) == @MpEnv
assert must(toPostcard(me)) == @PostEnv

# External native sum across all 3 formats.
const
  JsonSum = """{"One":{"id":7}}"""
  MpSum = [0x81'u8, 0xa3, 0x4f, 0x6e, 0x65, 0x81, 0xa2, 0x69, 0x64, 0x07]
  PostSum = [0x02'u8, 0x01, 0x0e]

let js = must(fromJson(JsonSum, Choice))
let ms = must(fromMsgPack(MpSum, Choice))
let ps = must(fromPostcard(PostSum, Choice))
for x in [js, ms, ps]:
  case x
  of One(id): assert int(id) == 7
  else: assert false
assert must(toJson(ps)) == JsonSum
assert must(toMsgPack(js)) == @MpSum
assert must(toPostcard(ms)) == @PostSum

# Table[string, int] and seq[Table[string, int]] across all 3 formats.
const
  JsonTab = """{"a":7}"""
  MpTab = [0x81'u8, 0xa1, 0x61, 0x07]
  PostTab = [0x01'u8, 0x01, 0x61, 0x0e]
  JsonTabs = """[{"a":7},{"b":9}]"""
  MpTabs = [0x92'u8, 0x81, 0xa1, 0x61, 0x07, 0x81, 0xa1, 0x62, 0x09]
  PostTabs = [0x02'u8, 0x01, 0x01, 0x61, 0x0e, 0x01, 0x01, 0x62, 0x12]

assert must(fromJson(JsonTab, Table[string, int])).getOrDefault("a") == 7
assert must(fromMsgPack(MpTab, Table[string, int])).getOrDefault("a") == 7
assert must(fromPostcard(PostTab, Table[string, int])).getOrDefault("a") == 7

for tabs in [must(fromJson(JsonTabs, seq[Table[string, int]])),
    must(fromMsgPack(MpTabs, seq[Table[string, int]])),
    must(fromPostcard(PostTabs, seq[Table[string, int]]))]:
  assert tabs.len == 2 and tabs[0].getOrDefault("a") == 7 and tabs[1].getOrDefault("b") == 9
