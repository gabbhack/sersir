# id: untaggedEmpty
# mode: check
# category: schema
# expect: sersir: untagged has multiple empty branches
import sersir, named
type Item {.serde(untagged).} = object
  case
  of A: discard
  of B: discard
var input = script(@[], @[])
discard decode(input, Item)
