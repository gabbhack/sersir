# id: proto4PositionalInternalTagRead
# mode: check
# category: schema
# expect: sersir: this schema requires a named record format
import sersir, packed
type Signal {.serde(tag("type")).} = object
  case
  of Off: discard
  of On: level: int
var d = reader([])
discard decode(d, Signal)
