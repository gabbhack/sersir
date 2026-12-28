# id: contentCollision
# mode: check
# category: schema
# expect: sersir: tag and content require distinct keys
import sersir, named
type Item {.serde(tag("data"), content("data")).} = object
  case
  of A: discard
var input = script(@[], @[])
discard decode(input, Item)
