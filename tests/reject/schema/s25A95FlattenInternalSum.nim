# id: s25A95FlattenInternalSum
# mode: check
# category: schema
# expect: sersir: flattenable supports only untagged native sums
import sersir, named
type
  IntSum {.serde(flattenable, tag("type")).} = object
    case
    of A: a: int
    of B: b: string
  Bad {.serde.} = object
    item {.flatten.}: IntSum
var r = script(@[], @[])
discard decode(r, Bad)
