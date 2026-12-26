# id: r2ViaSeqHidden
# mode: check
# category: schema
# expect: sersir: private field Hidden.cache on public boundary (reached via Envelope.items) requires an explicit owner policy
import sersir, packed
type
  Hidden {.serde.} = object
    id*: int
    cache: int
  Envelope* {.serde.} = object
    items* {.via(seq[Hidden]).}: int
func toWire(x: int; w: typedesc[seq[Hidden]]): seq[Hidden] = @[Hidden(id: x, cache: 9)]
var w: PackedWriter
discard encode(w, Envelope(items: 1))
