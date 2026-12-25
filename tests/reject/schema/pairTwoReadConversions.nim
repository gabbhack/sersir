# id: pairTwoReadConversions
# mode: check
# category: schema
# expect: sersir: conflicting read conversions on Row.n
import sersir, packed
func f1(x: int): int = x
func f2(x: string): int = x.len
func g(x: int): int = x
type Row {.serde.} = object
  n {.fromWire(int, f1), tryFrom(string, f2), into(g).}: int
var w: PackedWriter
discard encode(w, Row(n: 1))
