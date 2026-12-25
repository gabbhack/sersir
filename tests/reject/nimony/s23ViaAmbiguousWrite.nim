# id: s23ViaAmbiguousWrite
# mode: check
# category: nimony
# expect: ambiguous call
import sersir, packed
type Box {.serialize(via(int)).} = object
  n: int
func toWire(x: Box; w: typedesc[int]): int = x.n
func toWire(x: Box; w: typedesc[int]): int = x.n + 1
var w: PackedWriter
discard encode(w, Box(n: 1))
