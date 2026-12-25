# id: selfRead
# mode: check
# category: schema
# expect: sersir: cyclic via conversion on X
import sersir, packed
type X {.deserialize(via(X)).} = object
  n: int
func fromWire(x: X; t: typedesc[X]): X = x
var d = reader([])
discard decode(d, X)
