# id: s23RemovedModelFromWire
# mode: check
# category: schema
# expect: sersir: unknown option fromWire on Row
import sersir, packed
func f(x: int): int = x
type Row {.deserialize(fromWire(int, f)).} = object
  n: int
var r = reader([])
discard decode(r, Row)
