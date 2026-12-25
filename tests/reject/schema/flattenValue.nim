# id: flattenValue
# mode: check
# category: schema
# expect: flatten requires a value record on Row.part
import sersir, packed
type Row {.serde.} = object
  part {.flatten.}: int
var d = reader([])
discard decode(d, Row)
