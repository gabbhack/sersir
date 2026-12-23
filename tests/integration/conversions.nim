import sersir, sersir_json, sersir_json/io, sersir_msgpack, checkcalls
import std/[assertions, streams]

proc port(x: int): int {.raises: SerdeFailure.} =
  if x < 1 or x > 65535: reject(outOfRange, "invalid port")
  result = x

type Endpoint {.serde.} = object
  number {.aliases("port"), tryFrom(int, port), tryInto(port).}: int

let json = """[{"port":0}]"""
let msg = [0x91'u8, 0x81, 0xa4, 112, 111, 114, 116, 0]
template fails(call: untyped; pointer: string) {.untyped.} =
  block:
    let err = rejected(call)
    assert err.kind == outOfRange and err.message == "invalid port" and err.path == pointer

fails(fromJson(json, seq[Endpoint]), "/0/port")
fails(readJson(newStringStream(json), seq[Endpoint]), "/0/port")
fails(fromMsgPack(msg, seq[Endpoint]), "/0/port")
let bad = @[Endpoint(number: 0)]
fails(toJson(bad), "/0/number")
fails(toMsgPack(bad), "/0/number")

template failedWrite(call: untyped; output: untyped) {.untyped.} =
  try:
    call
    panic "expected conversion failure"
  except SerdeFailure as failure:
    let err = diagnostic(failure)
    assert err.kind == outOfRange and err.message == "invalid port"
    assert err.path == "/0/number" and output.len == 0

var text = "old output"
var bytes = @[1'u8]
failedWrite(toJsonInto(text, bad), text)
failedWrite(toMsgPackInto(bytes, bad), bytes)
