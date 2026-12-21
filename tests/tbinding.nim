## Only the model declarations, never same-named client symbols, control the wire.
import sersir, named, packed, std/[assertions, result]
from bindmodels import Item, Preset, Row, Pred, Box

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
let item = decode(d, Item).get(default(Item))
assert item.member == 7 and item.plus == 3
assert item.nested == 14 and item.explicit == 3
assert item.prefix == -7 and item.infix == 7
assert item.construct == 7 and item.specialized == 5
assert item.overloaded == 3
var w: KeyWriter
assert encode(w, Pred(n: 0)).get(@["bad"]) == @[]
var outp: PackedWriter
assert encode(outp, Row(n: 1)).get(@[]) == @[2'u8]
var input = reader([2'u8])
assert decode(input, Row).get(default(Row)).n == 1

var missing = script(@[], @[])
let box = decode(missing, Box[int, 4]).get(default(Box[int, 4]))
assert box.field == 5 and box.size == 4
var boxKeys: KeyWriter
assert encode(boxKeys, box).get(@[]) == @["size"]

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
assert encode(sink, Directional(n: 1)).get(@[]) == @[4'u8]
var source = reader([4'u8])
assert decode(source, Directional).get(default(Directional)).n == 1
var extra = script(@["x"], @[1])
assert decode(extra, Policy).error(default(SerdeError)).kind == unknownField
