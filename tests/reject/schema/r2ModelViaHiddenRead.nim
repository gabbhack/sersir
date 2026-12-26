# id: r2ModelViaHiddenRead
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
func fromWire(x: Hidden; t: typedesc[Envelope]): Envelope = Envelope(data: x.id)
var r = reader([1'u8, 2])
discard decode(r, Envelope)
