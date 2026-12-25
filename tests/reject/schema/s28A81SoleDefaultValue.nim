# id: s28A81SoleDefaultValue
# mode: check
# category: schema
# expect: sersir: untagged branch needs a stable visible key
import sersir, named
type Bad {.serde(untagged).} = object
  case
  of A: x {.defaultValue: 1.}: int
  of B: discard
var r = script(@[], @[])
discard decode(r, Bad)
