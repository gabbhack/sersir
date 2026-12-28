# id: noKeys
# mode: check
# category: schema
# expect: sersir: untagged branch needs a stable visible key
import sersir, packed
type Invisible {.serialize.} = object
  case kind {.untagged.}: bool
  of true: hidden {.skipSerializeIf(isZero).}: int
  else: discard
var w: PackedWriter
discard encode(w, Invisible())
