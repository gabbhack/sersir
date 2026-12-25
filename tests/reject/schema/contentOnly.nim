# id: contentOnly
# mode: check
# category: schema
# expect: sersir: content requires tag
import sersir, named
type Item {.serde(content("data")).} = object
  case
  of A: discard
var input = script(@[], @[])
discard decode(input, Item)
