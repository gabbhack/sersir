# id: s25A95FlattenInternalUnmarked
# mode: check
# category: schema
# expect: sersir: cannot flatten internally tagged native sum IntSum at Bad.item; Sersir 1.0 supports flattening only untagged native sums
import sersir, named
type
  IntSum {.serde(tag("type")).} = object
    case
    of A: a: int
    of B: b: string
  Bad {.serde.} = object
    item {.flatten.}: IntSum
var r = script(@[], @[])
discard decode(r, Bad)
