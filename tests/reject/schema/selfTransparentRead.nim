# id: selfTransparentRead
# mode: check
# category: schema
# expect: sersir: model conversion cannot use itself
import sersir, packed
type Id {.deserialize(transparent).} = object
  n {.fromWire(Id, unwrap).}: int
func unwrap(x: Id): int = x.n
var d = reader([1'u8])
discard decode(d, Id)
