import sersir, sersir_json, sersir_json/io, sersir_msgpack, checkcalls
import std/[assertions, streams]

type PortNum = distinct int
proc fromWire(x: int; t: typedesc[PortNum]): PortNum {.raises: SerdeFailure.} =
  if x < 1 or x > 65535: reject(outOfRange, "invalid port")
  result = PortNum(x)
proc toWire(x: PortNum; w: typedesc[int]): int {.raises: SerdeFailure.} =
  let n = int(x)
  if n < 1 or n > 65535: reject(outOfRange, "invalid port")
  result = n

type Endpoint {.serde.} = object
  number {.aliases("port"), via(int).}: PortNum

let json = """[{"port":0}]"""
let msg = [0x91'u8, 0x81, 0xa4, 112, 111, 114, 116, 0]
template fails(call: untyped; pointer: string) {.untyped.} =
  block:
    let err = rejected(call)
    assert err.kind == outOfRange and err.message == "invalid port" and err.path == pointer

fails(fromJson(json, seq[Endpoint]), "/0/port")
fails(readJson(newStringStream(json), seq[Endpoint]), "/0/port")
fails(fromMsgPack(msg, seq[Endpoint]), "/0/port")
let bad = @[Endpoint(number: PortNum(0))]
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
