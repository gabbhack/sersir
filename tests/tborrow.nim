## The read-only slices point at the caller's storage, including inline strings.
import sersir/derive
import std/[assertions, result, opt]
from packed import reader, PackedWriter, fromPackedBorrowed

serde:
  type
    Packet[T] = object
      payload: T
      id: int

proc checkBytes() =
  let data = @[3'u8, 0, 128, 255, 7]
  case fromPackedBorrowed(data, Packet[ByteSpan])
  of Ok(doc):
    let x = doc[doc.value.payload]
    assert cast[uint](addr x[0]) == cast[uint](addr data[1])
    assert x == [0'u8, 128, 255] and doc.value.id == 7
    var s = default(PackedWriter)
    let row = Packet[openArray[byte]](payload: x, id: doc.value.id)
    assert encode(s, row).get(@[]) == data
  of Err(e): assert false, e.message
  var d = reader(data)
  case decode(d, Packet[seq[byte]])
  of Ok(v):
    assert v.payload == @[0'u8, 128, 255] and v.id == 7
    assert cast[uint](addr v.payload[0]) != cast[uint](addr data[1])
    var s = default(PackedWriter)
    assert encode(s, v).get(@[]) == data
  of Err(e): assert false, e.message
  let short = @[2'u8, 1]
  let bad = fromPackedBorrowed(short, Packet[ByteSpan]).error(default(SerdeError))
  assert bad.kind == invalidSyntax and bad.path == "/payload"
  let empty = [0'u8]
  case fromPackedBorrowed(empty, ByteSpan)
  of Ok(doc): assert doc[doc.value].len == 0
  of Err(e): assert false, e.message

proc byteStart(bytes: openArray[byte]): uint {.raises: SerdeFailure.} =
  if bytes.len == 0: reject(invalidValue, "empty bytes")
  if bytes == [0'u8, 255]: return 1'u
  result = cast[uint](addr bytes[0])
proc byteHook[D: Deserializer](d: var D): uint {.raises: SerdeFailure.} = d.readByteSlice(byteStart)

serde:
  type
    ByteProbe = object
      start {.deserializeWith(byteHook).}: uint
      id: int

proc checkHooks() =
  let data = @[3'u8, 0, 128, 255, 7]
  var d = reader(data)
  let v = decode(d, ByteProbe).get(default(ByteProbe))
  assert v.start == cast[uint](addr data[1]) and v.id == 7

checkBytes()
checkHooks()
