import sersir, sersir/series, packed, named, operationmodel, std/result
from slotmodels import Wide

proc default*[T: object](t: typedesc[T]): T = panic "unexpected default"
func len*[T](x: T): int = 0
proc inc*(x: var int) = x = x + 2
func `<`*(x, y: int): bool = true
func `<`*(x, y: int64): bool = true
func `>`*(x, y: uint64): bool = true
func `$`*(x: int): string = "client"
func `&`*(x, y: string): string = "client"
func `not`*(x: bool): bool = x
func `or`*(x, y: bool): bool = true
func `and`*(x, y: bool): bool = false

# Homogeneous groups have their own storage and validation path.
var empty = script(@[], @[])
failure(decode(empty, Wide), missingField, "/a")
var full = reader([1'u8, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16])
case decode(full, Wide)
of Ok(x): same(x.p, 16)
of Err(e): panic e.message

# Closed iteration and validation, open element codecs.
type Value = distinct int
proc serialize*(w: var PackedWriter; x: Value) {.raises: SerdeFailure.} = w.writeInt(int64(x) + 1)
proc deserialize*(d: var PackedReader; t: typedesc[Value]): Value {.raises: SerdeFailure.} = Value(d.readInt() + 1)
var items = reader([2'u8, 3, 4])
let values = decode(items, seq[Value]).get(@[])
var sequence, fixed, product: PackedWriter
same(encode(sequence, values).get(@[]), @[2'u8, 5, 6])
same(encode(fixed, [3, 4]).get(@[]), @[2'u8, 3, 4])
same(encode(product, (3, 4)).get(@[]), @[2'u8, 3, 4])
var short = reader([1'u8, 2])
failure(decode(short, array[2, int]), invalidValue, "/1")
var broken = reader([2'u8])
failure(decode(broken, (int, int)), invalidSyntax, "/0")
var integer = reader([77'u8])
same(int(decode(integer, uint8).get(0'u8)), 77)
var total = 0
proc eat(s: var int; v: sink int) {.raises: SerdeFailure.} = s += v
var stream = reader([2'u8, 3, 4])
try:
  same(readSeries(stream, int, total, eat), 2)
  same(total, 7)
except SerdeFailure as e: panic diagnostic(e).message
