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
template emit*[T](v: Id; w: untyped) = serialize(w, 99)
proc take*(r: var Named): int = 99
proc offset*[T](r: var Named): int = 99

# Ordinary codecs and adapter operations must still find this module.
proc serialize*[S: Serializer](s: var S; v: Id) {.raises: SerdeFailure.} = serialize(s, int(v))
proc deserialize*[D: Deserializer](d: var D; t: typedesc[Id]): Id {.raises: SerdeFailure.} = Id(deserialize(d, int))

template namedFields*(s: PackedWriter): bool = true

var writer: PackedWriter
assert must(encode(writer, RowOut[Id](c: Id(3)))) == @[6'u8, 0, 0, 0]
var d = script(@["a", "b", "c", "d", "e"], @[1, 2, 3, 4, 5])
let row = must(decode(d, RowIn[Id]))
assert int(row.a) == 1 and int(row.c) == 3
assert row.d == 5 and row.e == 7 and row.f == 5
var unknown = script(@["other"], @[])
let e = rejected(decode(unknown, RowIn[Id]))
assert e.kind == unknownField and e.message == "owner:other"
