# id: pairConversionBadReadReturn
# mode: check
# category: nimony
# expect: expected: int64 but got: string
import sersir, packed
func badFrom(x: int): string = "x"
func goodInto(x: int): int = x
type Row {.serde.} = object
  n {.fromWire(int, badFrom), into(goodInto).}: int
var r = reader([1'u8])
discard decode(r, Row)
