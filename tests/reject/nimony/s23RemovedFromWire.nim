# id: s23RemovedFromWire
# mode: check
# category: nimony
# expect: expected pragma
import sersir, packed
func f(x: int): int = x
type Row {.deserialize.} = object
  n {.fromWire(int, f).}: int
var r = reader([])
discard decode(r, Row)
