# id: s28A81SoleSkipped
# mode: check
# category: schema
# expect: sersir: untagged branch needs a stable visible key
import sersir, named
type Bad {.serde(untagged).} = object
  case
  of A: x {.skipped, defaultValue: 1.}: int
  of B: y: int
var r = script(@[], @[])
discard decode(r, Bad)
