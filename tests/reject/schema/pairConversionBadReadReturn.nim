# id: pairConversionBadReadReturn
# mode: check
# category: schema
# expect: sersir: fromWire must return declared target type on Row.n
import sersir, packed
func fromWire(x: int; t: typedesc[int]): string = "x"
type Row {.serde.} = object
  n {.via(int).}: int
var r = reader([1'u8])
discard decode(r, Row)
