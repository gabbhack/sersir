# id: a57ConditionalSkipStillPublishes
# mode: check
# category: schema
# expect: sersir: private field Hidden.cache on public boundary (reached via Envelope.hidden)
import sersir, named
type
  Hidden {.serde.} = object
    id*: int
    cache: string
  Envelope* {.serialize.} = object
    id*: int
    hidden* {.skipSerializeIf(isEmpty).}: Hidden
func isEmpty(h: Hidden): bool = h.id == 0
var w: KeyWriter
discard encode(w, Envelope(id: 1, hidden: Hidden(id: 1, cache: "pub")))
