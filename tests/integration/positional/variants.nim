## Three-format (JSON, MessagePack, Postcard) verification for A78:
## External native sum with shared fields before/after case, empty variant,
## and mixed native + explicit case (positional 0-based constructor index + payload).
import std/assertions
import sersir, sersir_json, sersir_msgpack, sersir_postcard, checkcalls

type
  Packet {.serde(renameAll(CamelCase)).} = object
    header: int
    case
    of Data: size: int
    of Ping: discard
    footer: int

  MixedPacket {.serde(renameAll(CamelCase)).} = object
    header: int
    case
    of Data: size: int
    of Ping: discard
    case flagged: bool
    of true: code: int
    else: discard
    footer: int

# External native sum with shared fields before and after case across all 3 formats
let d = Packet.Data(header: 1, size: 10, footer: 2)
let p = Packet.Ping(header: 3, footer: 4)

let dPost = must(toPostcard(d))
let pPost = must(toPostcard(p))
# Constructor 0 (Data): zigzag(0)=0, beginRecord(3)=3, header=1->2, size=10->20, footer=2->4
assert dPost == @[0'u8, 3, 2, 20, 4]
# Constructor 1 (Ping): zigzag(1)=2, beginRecord(2)=2, header=3->6, footer=4->8
assert pPost == @[2'u8, 2, 6, 8]

let dFromPost = must(fromPostcard(dPost, Packet))
assert must(toJson(dFromPost)) == """{"data":{"header":1,"size":10,"footer":2}}"""
assert must(toPostcard(must(fromJson(must(toJson(d)), Packet)))) == dPost
assert must(toPostcard(must(fromMsgPack(must(toMsgPack(d)), Packet)))) == dPost

let pFromPost = must(fromPostcard(pPost, Packet))
assert must(toJson(pFromPost)) == """{"ping":{"header":3,"footer":4}}"""
assert must(toPostcard(must(fromJson(must(toJson(p)), Packet)))) == pPost
assert must(toPostcard(must(fromMsgPack(must(toMsgPack(p)), Packet)))) == pPost

# Unknown positional constructor index (zigzag(2)=4, zigzag(-1)=1) -> invalidValue at root ""
let badIdx = rejected(fromPostcard([4'u8, 0, 0], Packet))
assert badIdx.kind == invalidValue and badIdx.path == ""
let negIdx = rejected(fromPostcard([1'u8, 0, 0], Packet))
assert negIdx.kind == invalidValue and negIdx.path == ""

# Mixed native + explicit case with shared field before native case across all 3 formats
let m1 = MixedPacket.Data(header: 1, size: 5, flagged: true, code: 9, footer: 2)
let m1Post = must(toPostcard(m1))
let m1Round = must(fromPostcard(m1Post, MixedPacket))
assert must(toJson(m1Round)) == """{"data":{"header":1,"size":5,"flagged":true,"code":9,"footer":2}}"""
assert must(toPostcard(must(fromMsgPack(must(toMsgPack(m1)), MixedPacket)))) == m1Post

let m2 = MixedPacket.Ping(header: 4, flagged: false, footer: 6)
let m2Post = must(toPostcard(m2))
let m2Round = must(fromPostcard(m2Post, MixedPacket))
assert must(toJson(m2Round)) == """{"ping":{"header":4,"flagged":false,"footer":6}}"""
assert must(toPostcard(must(fromMsgPack(must(toMsgPack(m2)), MixedPacket)))) == m2Post
