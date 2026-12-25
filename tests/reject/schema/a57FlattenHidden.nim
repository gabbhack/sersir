# id: a57FlattenHidden
# mode: check
# category: schema
# expect: sersir: private field Envelope.flat.cache (owner Hidden) on public boundary requires an explicit owner policy
import sersir, packed
type
  Hidden {.flattenable.} = object
    id*: int
    cache: string
  Envelope* {.serde(skipPrivate).} = object
    flat* {.flatten.}: Hidden
var w: PackedWriter
discard encode(w, Envelope(flat: Hidden(id: 1, cache: "x")))
