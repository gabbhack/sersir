import checkcalls
import std/assertions
import sersir, packed
from wrapped import Wrapper, make

proc writeShift[S: Serializer](v: int; s: var S) = assert false
proc readShift[D: Deserializer](d: var D): int = 99
var writer: PackedWriter
assert must(encode(writer, make())) == @[2'u8]
var input = reader([2'u8])
assert must(decode(input, Wrapper)).payload.id == 1
when declared(markedmodels) or declared(Custom): {.error: "leaked nested module".}
