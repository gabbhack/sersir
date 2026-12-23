## Independent wire fixtures. JSON streams cannot seek back to a tag.
import std/[assertions, streams]
import sersir, sersir_json, sersir_json/io, sersir_msgpack, checkcalls

type
  Internal {.serde(tag("type"), renameAll(CamelCase)).} = object
    case
    of Circle: radius: int
    of Point: discard
  Adjacent {.serde(tag("type"), content("data"), renameAll(CamelCase)).} = object
    case
    of Circle: radius: int
    of Point: discard
  Bare {.serde(untagged).} = object
    case
    of Circle: radius: int
    of Point: discard

template example(model, json, bytes: untyped) {.untyped.} =
  block:
    let shape = model.Circle(radius: 10)
    assert must(toJson(shape)) == json
    assert must(toMsgPack(shape)) == @bytes
    assert must(toMsgPack(must(fromJson(json, model)))) == @bytes
    assert must(toMsgPack(must(readJson(newStringStream(json), model)))) == @bytes
    assert must(toJson(must(fromMsgPack(bytes, model)))) == json
    for i in 0 ..< bytes.len:
      discard rejected(fromMsgPack(bytes.toOpenArray(0, i-1), model))
    for i in 0 ..< json.len:
      discard rejected(fromJson(json.toOpenArray(0, i-1), model))

example(Internal, """{"type":"circle","radius":10}""",
  [0x82'u8, 0xa4, 116, 121, 112, 101, 0xa6, 99, 105, 114, 99, 108, 101, 0xa6, 114, 97, 100, 105, 117, 115, 10])
example(Adjacent, """{"type":"circle","data":{"radius":10}}""",
  [0x82'u8, 0xa4, 116, 121, 112, 101, 0xa6, 99, 105, 114, 99, 108, 101,
   0xa4, 100, 97, 116, 97, 0x81, 0xa6, 114, 97, 100, 105, 117, 115, 10])
example(Bare, """{"radius":10}""", [0x81'u8, 0xa6, 114, 97, 100, 105, 117, 115, 10])
let unordered = """{"data":{"radius":10},"type":"circle"}"""
assert rejected(readJson(newStringStream(unordered), Adjacent)).path == "/data"
let malformed = """{"type":"circle","data":{"radius":false}}"""
assert rejected(fromJson(malformed, Adjacent)).path == "/data/radius"
