# id: selfRead
# mode: check
# category: schema
# expect: sersir: model conversion cannot use itself
import sersir, packed
type X {.deserialize(tryFrom(X, same)).} = object
  n: int
func same(x: X): X = x
var d = reader([])
discard decode(d, X)
