# id: pairOneSidedConversion
# mode: check
# category: schema
# expect: sersir: paired schema requires both read and write conversions on Row.n
import sersir, packed
func f(x: int): int = x
type Row {.serde.} = object
  n {.fromWire(int, f).}: int
var r = reader([1'u8])
discard decode(r, Row)
