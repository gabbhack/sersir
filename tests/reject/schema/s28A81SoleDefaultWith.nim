# id: s28A81SoleDefaultWith
# mode: check
# category: schema
# expect: sersir: untagged branch needs a stable visible key
import sersir, named
func mk(): int = 1
type Bad {.serde(untagged).} = object
  case
  of A: x {.defaultWith(mk).}: int
  of B: discard
var r = script(@[], @[])
discard decode(r, Bad)
