# id: mixedFrom
# mode: check
# category: schema
# expect: sersir: conflicting read conversions
import sersir, packed
type X {.deserialize.} = object
  n {.fromWire(int, first), tryFrom(int, second).}: int
var d = reader([])
discard decode(d, X)
