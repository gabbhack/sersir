# id: explicitFirst
# mode: check
# category: schema
# expect: sersir: put the native sum before explicit case sections
import sersir, named
type Item {.serde(untagged).} = object
  case flag: bool
  of true: i: int
  else: discard
  case
  of A: value: int
  of B: discard
var input = script(@[], @[])
discard decode(input, Item)
