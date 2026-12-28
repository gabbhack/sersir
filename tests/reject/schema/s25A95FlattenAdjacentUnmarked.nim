# id: s25A95FlattenAdjacentUnmarked
# mode: check
# category: schema
# expect: sersir: cannot flatten adjacently tagged native sum AdjSum at Bad.item; Sersir 1.0 supports flattening only untagged native sums
import sersir, named
type
  AdjSum {.serde(tag("type"), content("data")).} = object
    case
    of A: a: int
    of B: b: string
  Bad {.serde.} = object
    item {.flatten.}: AdjSum
var r = script(@[], @[])
discard decode(r, Bad)
