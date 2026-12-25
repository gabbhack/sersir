# id: selfWrite
# mode: check
# category: schema
# expect: sersir: model conversion cannot use itself
import sersir, packed
type X {.serialize(into(same)).} = object
  n: int
func same(x: X): X = x
var w: PackedWriter
discard encode(w, X(n: 1))
