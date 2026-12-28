# id: flattenMisplaced
# mode: check
# category: schema
# expect: misplaced pragma flatten
import sersir, packed
type Row {.serde(flatten).} = object
  part: int
var d = reader([])
discard decode(d, Row)
