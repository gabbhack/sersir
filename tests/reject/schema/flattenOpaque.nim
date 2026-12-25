# id: flattenOpaque
# mode: check
# category: schema
# expect: sersir: cannot flatten string at Row.part; mark string with flattenable
import sersir, packed
type Row {.serde.} = object
  part {.flatten.}: string
var d = reader([])
discard decode(d, Row)
