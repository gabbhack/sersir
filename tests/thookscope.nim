## The module of an argument type is also a source of overloads (ADL),
## even on an explicitly specialized qualified call in Nimony 0.6.5.
import checkcalls
import sersir, named, packed, std/assertions
from hookscope import RowIn, RowOut

type Id = distinct int
func hide*[T](v: Id): bool = false
func omit*[T](v: Id): bool = false
func tmp*[T](v: Id): bool = false
func preset*[T](v: Id): int = 99
type
  EmitCodec[T] = object
  TakeCodec = object
  OffsetCodec[T] = object
proc serialize*[T; S: Serializer](w: var S; v: Id; c: typedesc[EmitCodec[T]]) {.raises: SerdeFailure.} = serialize(w, 99)
proc deserialize*(r: var Named; t: typedesc[int]; c: typedesc[TakeCodec]): int = 99
proc deserialize*[T](r: var Named; t: typedesc[int]; c: typedesc[OffsetCodec[T]]): int = 99

# Ordinary codecs and adapter operations must still find this module.
proc serialize*[S: Serializer](s: var S; v: Id) {.raises: SerdeFailure.} = serialize(s, int(v))
proc deserialize*[D: Deserializer](d: var D; t: typedesc[Id]): Id {.raises: SerdeFailure.} = Id(deserialize(d, int))

type NamedBytesWriter = object
  data: seq[byte]

func recordMode*(s: NamedBytesWriter): NamedLayout = NamedLayout()
proc writeInt*(s: var NamedBytesWriter; x: int64) {.raises: SerdeFailure.} =
  if x < 0 or x > 255: reject(outOfRange, "expected one byte")
  s.data.add byte(x)
proc writeBool*(s: var NamedBytesWriter; x: bool) = s.data.add byte(ord(x))
proc writePresence*(s: var NamedBytesWriter; present: bool) = s.writeBool(present)
proc writeString*(s: var NamedBytesWriter; x: string) {.raises: SerdeFailure.} =
  s.writeInt(int64(x.len))
  for c in x: s.data.add byte(c)
proc beginSeq*(s: var NamedBytesWriter; count: int) {.raises: SerdeFailure.} = s.writeInt(int64(count))
proc writeElement*(s: var NamedBytesWriter; index: ElementPosition) = discard
proc endSeq*(s: var NamedBytesWriter) = discard
proc beginRecord*(s: var NamedBytesWriter; count: int) = discard
proc writeField*(s: var NamedBytesWriter; index: RecordPosition; name: string) = discard
proc endRecord*(s: var NamedBytesWriter) = discard
proc finishWrite*(s: var NamedBytesWriter): seq[byte] = move(s.data)

var writer: NamedBytesWriter
assert must(encode(writer, RowOut[Id](c: Id(3)))) == @[6'u8, 0, 0, 0]
var d = script(@["a", "b", "c", "d", "e"], @[1, 2, 3, 4, 5])
let row = must(decode(d, RowIn[Id]))
assert int(row.a) == 1 and int(row.c) == 3
assert row.d == 5 and row.e == 7 and row.f == 5
var unknown = script(@["other"], @[])
let e = rejected(decode(unknown, RowIn[Id]))
assert e.kind == unknownField and e.message == "owner:other"
