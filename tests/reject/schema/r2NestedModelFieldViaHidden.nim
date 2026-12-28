# id: r2NestedModelFieldViaHidden
# mode: check
# category: schema
# expect: sersir: private field Hidden.cache on public boundary (reached via Envelope.mid -> Mid.x) requires an explicit owner policy
import sersir, packed
type
  Hidden {.serde.} = object
    id*: int
    cache: int
  Mid {.serde.} = object
    x* {.via(Hidden).}: int
  LocalEnv {.serde.} = object
    mid*: Mid
  Envelope* {.serde.} = object
    mid*: Mid
func toWire(x: int; w: typedesc[Hidden]): Hidden = Hidden(id: x, cache: 9)
var w1: PackedWriter
discard encode(w1, LocalEnv(mid: Mid(x: 1)))
var w2: PackedWriter
discard encode(w2, Envelope(mid: Mid(x: 1)))
