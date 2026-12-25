# id: widerEffectViaRead
# mode: check
# category: nimony
# expect: cannot leave a routine that raises
import sersir, packed
proc fromWire(x: int; t: typedesc[int]): int {.raises.} =
  raise ValueError
type X {.deserialize.} = object
  n {.via(int).}: int
var d = reader([])
discard decode(d, X)
