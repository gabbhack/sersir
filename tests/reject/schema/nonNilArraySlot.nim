# id: nonNilArraySlot
# mode: check
# category: schema
# expect: sersir: cannot default a non-nil reference in an array or tuple
import sersir, packed
type Node {.serde.} = ref object
  x: int
var d = reader([2'u8, 1, 2])
discard decode(d, array[2, Node])
