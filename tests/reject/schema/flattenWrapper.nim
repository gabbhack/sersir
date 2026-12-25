# id: flattenWrapper
# mode: check
# category: schema
# expect: cannot flatten a transparent wrapper on Row.part
import sersir, packed
type
  Part {.serde(transparent).} = object
    id: int
  Row {.serde.} = object
    part {.flatten.}: Part
var d = reader([])
discard decode(d, Row)
