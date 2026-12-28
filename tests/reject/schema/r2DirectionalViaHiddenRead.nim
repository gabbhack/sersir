# id: r2DirectionalViaHiddenRead
# mode: check
# category: schema
# expect: sersir: private field Hidden.cache on public boundary (reached via Envelope.data) requires an explicit owner policy
import sersir, packed
type
  Hidden {.deserialize.} = object
    id*: int
    cache: int
  Envelope* {.deserialize.} = object
    data* {.via(Hidden).}: int
func fromWire(x: Hidden; t: typedesc[int]): int = x.id
var r = reader([1'u8, 2])
discard decode(r, Envelope)
