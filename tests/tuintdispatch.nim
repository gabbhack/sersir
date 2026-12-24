## Native uint operations must work through a checked generic codec too.
import checkcalls, std/assertions
include packed

# Encode two uint values as markers distinct from their signed encoding.
proc writeUInt*(s: var PackedWriter; x: uint64) {.raises: SerdeFailure.} =
  if x == high(uint64): s.writeInt(128)
  elif x == 1: s.writeInt(129)
  else: reject(outOfRange, "unexpected test value")

proc readUInt*(d: var PackedReader): uint64 {.raises: SerdeFailure.} =
  case d.readInt()
  of 128: result = high(uint64)
  of 129: result = 1
  else: reject(invalidValue, "unexpected marker")

type Id = distinct uint64

proc serialize*[S: Serializer](s: var S; id: Id) {.raises: SerdeFailure.} =
  serialize(s, uint64(id))

proc deserialize*[D: Deserializer](d: var D; t: typedesc[Id]): Id {.raises: SerdeFailure.} =
  Id(deserialize(d, uint64))

var raw, wrapped: PackedWriter
assert must(encode(raw, 1'u64)) == @[129'u8]
assert must(encode(wrapped, Id(1))) == @[129'u8]
var d = reader([128'u8])
assert uint64(must(decode(d, Id))) == high(uint64)
var small = reader([128'u8])
assert rejected(decode(small, uint8)).kind == outOfRange
