# id: r2FieldViaHiddenWrite
# mode: check
# category: schema
# expect: sersir: private field Hidden.cache on public boundary (reached via Envelope.data) requires an explicit owner policy
import sersir, packed
type
  Hidden {.serde.} = object
    id*: int
    cache: int
  Envelope* {.serde.} = object
    data* {.via(Hidden).}: int
func toWire(x: int; w: typedesc[Hidden]): Hidden = Hidden(id: x, cache: 9)
var w: PackedWriter
discard encode(w, Envelope(data: 1))
