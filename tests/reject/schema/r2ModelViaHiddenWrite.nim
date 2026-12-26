# id: r2ModelViaHiddenWrite
# mode: check
# category: schema
# expect: sersir: private field Hidden.cache on public boundary (reached via Envelope) requires an explicit owner policy
import sersir, packed
type
  Hidden {.serde.} = object
    id*: int
    cache: int
  Envelope* {.serde(via(Hidden)).} = object
    data*: int
func toWire(x: Envelope; w: typedesc[Hidden]): Hidden = Hidden(id: x.data, cache: 9)
var w: PackedWriter
discard encode(w, Envelope(data: 1))
