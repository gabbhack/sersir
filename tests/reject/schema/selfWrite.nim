# id: selfWrite
# mode: check
# category: schema
# expect: sersir: cyclic via conversion on X
import sersir, packed
type X {.serialize(via(X)).} = object
  n: int
func toWire(x: X; w: typedesc[X]): X = x
var w: PackedWriter
discard encode(w, X(n: 1))
