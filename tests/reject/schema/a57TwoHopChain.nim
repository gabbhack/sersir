# id: a57TwoHopChain
# mode: check
# category: schema
# expect: sersir: private field Hidden.cache on public boundary (reached via Envelope.items -> Middle.maybe)
import std/opt
import sersir, packed
type
  Hidden {.serde.} = object
    id*: int
    cache: string
  Middle {.serde.} = object
    maybe*: Opt[Hidden]
  Envelope* {.serde.} = object
    items*: seq[Middle]
var w: PackedWriter
discard encode(w, Hidden(id: 1, cache: "local"))
discard encode(w, Envelope(items: @[Middle(maybe: some(Hidden(id: 2, cache: "pub")))]))
