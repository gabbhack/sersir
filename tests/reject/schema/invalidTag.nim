# id: invalidTag
# mode: check
# category: schema
# expect: sersir: tag requires a nonempty string literal
import sersir, named
type Item {.serde(tag(7)).} = object
  case
  of A: discard
var input = script(@[], @[])
discard decode(input, Item)
