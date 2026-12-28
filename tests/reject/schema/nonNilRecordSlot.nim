# id: nonNilRecordSlot
# mode: check
# category: schema
# expect: sersir: cannot default a non-nil reference in an array or tuple
import sersir, packed
type
  Node {.serde.} = ref object
    x: int
  Row {.serde.} = object
    node: Node
var d = reader([1'u8, 2])
discard decode(d, array[1, Row])
