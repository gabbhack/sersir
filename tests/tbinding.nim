## Only the model declarations, never same-named client symbols, control the wire.
import checkcalls
import sersir, named, packed, std/assertions
from bindmodels import Item, Preset, Row, Pred, Box, BoxOut

const settings = Preset(n: 99)
func `+`(a, b: int): int =
  if a == 1 and b == 2: 77
  else: system.`+`(a, b)
func `-`(v: Preset): int = 99
func `**`(a, b: int): int = 77
func root(): Preset = settings
func omit[T](v: T): bool = false
type Tag = object
type Offset[T] = object

var d = script(@[], @[])
let item = must(decode(d, Item))
assert item.member == 7 and item.plus == 3
assert item.nested == 14 and item.explicit == 3
assert item.prefix == -7 and item.infix == 7
assert item.construct == 7 and item.specialized == 5
assert item.overloaded == 3
var w: KeyWriter
assert must(encode(w, Pred(n: 0))) == @[]
var outp: PackedWriter
assert must(encode(outp, Row(n: 1))) == @[2'u8]
var input = reader([2'u8])
assert must(decode(input, Row)).n == 1

var missing = script(@[], @[])
let box = must(decode(missing, Box[int, 4]))
assert box.field == 5 and box.size == 4
var boxKeys: KeyWriter
assert must(encode(boxKeys, BoxOut[int, 4](field: box.field, size: box.size))) == @["size"]

# Exercise local private specializations and all directional hooks.
proc put[T](v: T; w: var PackedWriter) {.untyped, raises: SerdeFailure.} = serialize(w, v + 3)
proc take[T](d: var PackedReader): T {.untyped, raises: SerdeFailure.} = deserialize(d, T) - 3
proc report[T](name, key: string) {.raises: SerdeFailure.} = reject(unknownField, name & key)
type
  Directional {.serde.} = object
    n {.serializeWith(put[int]), deserializeWith(take[int]).}: int
  Policy {.serde(onUnknownKeys(report[int])).} = object
    id: int
var sink: PackedWriter
assert must(encode(sink, Directional(n: 1))) == @[4'u8]
var source = reader([4'u8])
assert must(decode(source, Directional)).n == 1
var extra = script(@["x"], @[1])
assert rejected(decode(extra, Policy)).kind == unknownField
