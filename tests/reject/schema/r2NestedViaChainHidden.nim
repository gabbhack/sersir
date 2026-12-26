# id: r2NestedViaChainHidden
# mode: check
# category: schema
# expect: sersir: private field Hidden.cache on public boundary (reached via Envelope -> Mid) requires an explicit owner policy
import sersir, packed
type
  Hidden {.serde.} = object
    id*: int
    cache: int
  Mid {.serde(via(Hidden)).} = object
    n*: int
  Envelope* {.serde(via(Mid)).} = object
    data*: int
func toWire(x: Envelope; w: typedesc[Mid]): Mid = Mid(n: x.data)
func toWire(x: Mid; w: typedesc[Hidden]): Hidden = Hidden(id: x.n, cache: 9)
var w: PackedWriter
discard encode(w, Envelope(data: 1))
