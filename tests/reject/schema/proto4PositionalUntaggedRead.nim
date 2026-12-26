# id: proto4PositionalUntaggedRead
# mode: check
# category: schema
# expect: sersir: this schema requires a named record format
import sersir, packed
type Bare {.serde(untagged).} = object
  case
  of A: x: int
  of B: discard
var d = reader([])
discard decode(d, Bare)
