## The read-only slices point at the caller's storage, including inline strings.
import checkcalls
import sersir
import std/[assertions, opt]
from packed import reader, PackedWriter, fromPackedBorrowed

type
  Packet[T] {.serde.} = object
    payload: T
    id: int
proc checkBytes() =
  let data = @[3'u8, 0, 128, 255, 7]
  try:
    let doc = fromPackedBorrowed(data, Packet[ByteSpan])
    let x = doc[doc.value.payload]
    assert cast[uint](addr x[0]) == cast[uint](addr data[1])
    assert x == [0'u8, 128, 255] and doc.value.id == 7
    var s = default(PackedWriter)
    let row = Packet[openArray[byte]](payload: x, id: doc.value.id)
    assert must(encode(s, row)) == data
  except SerdeFailure as failure: panic diagnostic(failure).message
  var d = reader(data)
  try:
    let v = decode(d, Packet[seq[byte]])
    assert v.payload == @[0'u8, 128, 255] and v.id == 7
    assert cast[uint](addr v.payload[0]) != cast[uint](addr data[1])
    var s = default(PackedWriter)
    assert must(encode(s, v)) == data
  except SerdeFailure as failure: panic diagnostic(failure).message
  let short = @[2'u8, 1]
  let bad = rejected(fromPackedBorrowed(short, Packet[ByteSpan]))
  assert bad.kind == invalidSyntax and bad.path == "/payload"
  let empty = [0'u8]
  try:
    let doc = fromPackedBorrowed(empty, ByteSpan)
    assert doc[doc.value].len == 0
  except SerdeFailure as failure: panic diagnostic(failure).message

proc byteStart(bytes: openArray[byte]): uint {.raises: SerdeFailure.} =
  if bytes.len == 0: reject(invalidValue, "empty bytes")
  if bytes == [0'u8, 255]: return 1'u
  result = cast[uint](addr bytes[0])
type ByteHook = object
proc deserialize[D: Deserializer](d: var D; t: typedesc[uint]; c: typedesc[ByteHook]): uint {.raises: SerdeFailure.} =
  d.readByteSlice(byteStart)

type
  ByteProbe {.deserialize.} = object
    start {.with(ByteHook).}: uint
    id: int
proc checkHooks() =
  let data = @[3'u8, 0, 128, 255, 7]
  var d = reader(data)
  let v = must(decode(d, ByteProbe))
  assert v.start == cast[uint](addr data[1]) and v.id == 7

checkBytes()
checkHooks()
