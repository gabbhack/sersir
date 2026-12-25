# id: flattenRef
# mode: check
# category: schema
# expect: flatten requires a value record on Row.part
import sersir, packed
type
  Part = ref object
    id: int
  Row {.serde.} = object
    part {.flatten.}: Part
var d = reader([])
discard decode(d, Row)
