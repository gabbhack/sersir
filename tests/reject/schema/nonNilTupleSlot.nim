# id: nonNilTupleSlot
# mode: check
# category: schema
# expect: sersir: cannot default a non-nil reference in an array or tuple
import sersir, packed
type Node {.serde.} = ref object
  x: int
type Alias = Node
var d = reader([2'u8, 1, 2])
discard decode(d, (int, Alias))
