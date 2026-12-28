# id: a57OrderEnvelopeThenLocal
# mode: check
# category: schema
# expect: sersir: private field Hidden.cache on public boundary (reached via Envelope.items)
import sersir, packed
type
  Hidden {.serde.} = object
    id*: int
    cache: string
  Envelope* {.serde(skipPrivate).} = object
    items*: seq[Hidden]
var w: PackedWriter
discard encode(w, Envelope(items: @[Hidden(id: 2, cache: "pub")]))
discard encode(w, Hidden(id: 1, cache: "local"))
