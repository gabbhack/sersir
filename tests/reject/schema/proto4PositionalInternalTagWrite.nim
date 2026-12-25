# id: proto4PositionalInternalTagWrite
# mode: check
# category: schema
# expect: sersir: this schema requires a named record format
import sersir, packed
type Signal {.serde(tag("type")).} = object
  case
  of Off: discard
  of On: level: int
var w: PackedWriter
discard encode(w, Signal.Off())
