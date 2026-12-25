# id: s28A81SameTagContent
# mode: check
# category: schema
# expect: sersir: tag and content require distinct keys
import sersir, named
type Bad {.serde(tag("k"), content("k")).} = object
  case
  of A: x: int
  of B: discard
var r = script(@[], @[])
discard decode(r, Bad)
