# id: tagWithoutSum
# mode: check
# category: schema
# expect: sersir: sum layout requires a native sum
import sersir, named
type Item {.serde(tag("type")).} = object
  case kind: bool
  of true: i: int
  else: discard
var input = script(@[], @[])
discard decode(input, Item)
