## One schema and independent wire vectors for all three adapters.
import std/assertions
import sersir, sersir_json, sersir_msgpack, sersir_postcard, checkcalls

type
  Channel {.serde(fromWire(uint, channelFrom), into(raw), validate(nonzero)).} = object
    number: uint
  Reading[T] {.serde.} = object
    channel: Channel
    delta: int
    label: T
  Signal {.serde(tag("type")).} = object
    case
    of Off: discard
    of On: level: int

func channelFrom(n: uint): Channel = Channel(number: n)
func raw(c: Channel): uint = c.number
proc nonzero(c: Channel) {.raises: SerdeFailure.} =
  if c.number == 0: reject(invalidValue, "reserved channel")

let json = """{"channel":7,"delta":-2,"label":"OK"}"""
let msg = [0x83'u8, 0xa7, 99, 104, 97, 110, 110, 101, 108, 7,
  0xa5, 100, 101, 108, 116, 97, 0xfe, 0xa5, 108, 97, 98, 101, 108, 0xa2, 79, 75]
let wire = [3'u8, 7, 3, 2, 79, 75]
let a = must(fromJson(json, Reading[string]))
let b = must(fromMsgPack(msg, Reading[string]))
let c = must(fromPostcard(wire, Reading[string]))
assert a.channel.number == 7 and b.delta == -2 and c.label == "OK"
assert must(toMsgPack(a)) == msg
assert must(toPostcard(b)) == wire
assert must(toJson(c)) == json
try:
  let doc = fromPostcardBorrowed(wire, Reading[TextSpan])
  assert doc[doc.value.label] == "OK"
  assert toMsgPack(doc) == msg
except SerdeFailure as failure: panic diagnostic(failure).message

let bad = rejected(fromPostcard([1'u8, 3, 0, 3, 2, 79, 75], seq[Reading[string]]))
assert bad.kind == invalidValue and bad.path == "/0/channel" and bad.message == "reserved channel"
let small = DecodeLimits(maxStringBytes: 1)
let limited = rejected(fromPostcardBorrowed(wire, Reading[TextSpan], small))
assert limited.kind == outOfRange and limited.path == "/label"
assert rejected(toPostcard(Signal.Off())).kind == unsupportedValue
assert rejected(fromPostcard([0'u8, 0], Signal)).kind == unsupportedValue
