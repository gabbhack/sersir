# id: badCheck
# mode: check
# category: nimony
# expect: expected: string but got: int64
import sersir, packed
proc check(x: string) = discard
type X {.serde.} = object
  n {.validate(check).}: int
var d = reader([])
discard decode(d, X)
