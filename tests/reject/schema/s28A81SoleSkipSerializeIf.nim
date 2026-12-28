# id: s28A81SoleSkipSerializeIf
# mode: check
# category: schema
# expect: sersir: untagged branch needs a stable visible key
import sersir, named
func isZero(x: int): bool = x == 0
type Bad {.serialize(untagged).} = object
  case
  of A: x {.skipSerializeIf(isZero).}: int
  of B: discard
var w: KeyWriter
discard encode(w, Bad.A(x: 1))
