# id: s28A81SoleTypeDefault
# mode: check
# category: schema
# expect: sersir: untagged branch needs a stable visible key
import sersir, named
type Bad {.serde(untagged, defaultValue).} = object
  case
  of A: x: int
  of B: discard
var r = script(@[], @[])
discard decode(r, Bad)
