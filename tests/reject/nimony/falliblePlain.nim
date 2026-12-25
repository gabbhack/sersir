# id: falliblePlain
# mode: check
# category: nimony
# expect: (risky)
import sersir, packed
proc risky(x: int): int {.raises: SerdeFailure.} = reject(invalidValue, "failed")
type X {.deserialize.} = object
  n {.fromWire(int, risky).}: int
var d = reader([])
discard decode(d, X)
