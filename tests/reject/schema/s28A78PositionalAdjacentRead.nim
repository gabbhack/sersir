# id: s28A78PositionalAdjacentRead
# mode: check
# category: schema
# expect: sersir: this schema requires a named record format
import sersir, packed
type Adj {.serde(tag("type"), content("data")).} = object
  case
  of A: x: int
  of B: discard
var d = reader([])
discard decode(d, Adj)
