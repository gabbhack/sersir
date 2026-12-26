# id: flattenCase
# mode: check
# category: schema
# expect: sersir: cannot flatten Part at Row.part; mark Part with flattenable
import sersir, packed
type
  Part = object
    case kind: bool
    of true: id: int
    else: discard
  Row {.serde.} = object
    part {.flatten.}: Part
var d = reader([])
discard decode(d, Row)
