# id: a57OrderOwnerOptLocalFirst
# mode: check
# category: schema
# expect: sersir: private field Hidden.cache on public boundary (reached via Envelope.maybe)
import std/opt
import sersir, packed
type
  Hidden {.serde.} = object
    id*: int
    cache: string
  Envelope* {.serde(skipPrivate).} = object
    maybe*: Opt[Hidden]
var w: PackedWriter
discard encode(w, Hidden(id: 1, cache: "local"))
discard encode(w, Envelope(maybe: some(Hidden(id: 2, cache: "pub"))))
