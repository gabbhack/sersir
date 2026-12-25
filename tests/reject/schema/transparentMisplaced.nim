# id: transparentMisplaced
# mode: check
# category: schema
# expect: misplaced pragma transparent
import sersir, packed
type Row {.serde.} = object
  part {.transparent.}: int
var d = reader([])
discard decode(d, Row)
