# id: s23ViaWiderEffectWrite
# mode: check
# category: nimony
# expect: cannot leave a routine that raises
import sersir, packed
type Box {.serialize(via(int)).} = object
  n: int
proc toWire(x: Box; w: typedesc[int]): int {.raises.} =
  raise ValueError
var w: PackedWriter
discard encode(w, Box(n: 1))
