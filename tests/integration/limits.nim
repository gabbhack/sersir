## Same policy, model and failing field over a slice, a stream and binary input.
import sersir, sersir_json, sersir_json/io, sersir_msgpack, checkcalls
import std/[assertions, streams]

type Msg[T] {.serde.} = object
  x: T
let json = """{"x":"é","z":[0,1]}"""
let mp = [0x82'u8, 0xa1, 120, 0xa2, 0xc3, 0xa9, 0xa1, 122, 0x92, 0, 1]
let enough = DecodeLimits(maxDepth: 2, maxItems: 2, maxTotalItems: 4, maxStringBytes: 2)
let owned = must(fromJson(json, Msg[string], enough))
assert must(fromMsgPack(mp, Msg[string], enough)).x == owned.x
assert must(readJson(newStringStream(json), Msg[string], enough)).x == owned.x
template limited(call: untyped; pointer: string) {.untyped.} =
  block:
    let e = rejected(call)
    assert e.kind == outOfRange and e.path == pointer

let short = DecodeLimits(maxStringBytes: 1)
limited(fromJsonBorrowed(json, Msg[TextSpan], short), "/x")
limited(fromMsgPackBorrowed(mp, Msg[TextSpan], short), "/x")
limited(readJson(newStringStream(json), Msg[string], short), "/x")
for policy in [DecodeLimits(maxDepth: 1), DecodeLimits(maxTotalItems: 3)]:
  limited(fromJson(json, Msg[string], policy), "/z")
  limited(readJson(newStringStream(json), Msg[string], policy), "/z")
  limited(fromMsgPack(mp, Msg[string], policy), "/z")
