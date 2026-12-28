# id: a57OrderOwnerDirectEnvelopeFirst
# mode: check
# category: schema
# expect: sersir: private field Hidden.cache on public boundary (reached via Envelope.direct)
import sersir, packed
type
  Hidden {.serde.} = object
    id*: int
    cache: string
  Envelope* {.serde(skipPrivate).} = object
    direct*: Hidden
var w: PackedWriter
discard encode(w, Envelope(direct: Hidden(id: 2, cache: "pub")))
discard encode(w, Hidden(id: 1, cache: "local"))
