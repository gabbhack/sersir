# id: s25A95UntaggedWithoutFlattenable
# mode: check
# category: schema
# expect: sersir: cannot flatten Target at Bad.item; mark Target with flattenable
import sersir, named
type
  Target {.serde(untagged).} = object
    case
    of A: a: int
    of B: b: string
  Bad {.serde.} = object
    item {.flatten.}: Target
var r = script(@[], @[])
discard decode(r, Bad)
