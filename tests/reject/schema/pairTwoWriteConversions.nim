# id: pairTwoWriteConversions
# mode: check
# category: schema
# expect: sersir: conflicting write conversions on Row.n
import sersir, packed
func f(x: int): int = x
func g1(x: int): int = x
func g2(x: int): int = x
type Row {.serde.} = object
  n {.fromWire(int, f), into(g1), tryInto(g2).}: int
var w: PackedWriter
discard encode(w, Row(n: 1))
