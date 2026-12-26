# id: s28A78ExplicitBeforeNativeAdjacent
# mode: check
# category: schema
# expect: sersir: put the native sum before explicit case sections
import sersir, named
type Bad {.serde(tag("type"), content("data")).} = object
  case flag: bool
  of true: x: int
  else: discard
  case
  of Alpha: a: int
  of Beta: discard
var r = script(@[], @[])
discard decode(r, Bad)
