# id: s25A95FlattenExternalSum
# mode: check
# category: schema
# expect: sersir: cannot flatten externally tagged native sum ExtSum at Bad.item; Sersir 1.0 supports flattening only untagged native sums
import sersir, named
type
  ExtSum {.serde(flattenable).} = object
    case
    of A: a: int
    of B: b: string
  Bad {.serde.} = object
    item {.flatten.}: ExtSum
var r = script(@[], @[])
discard decode(r, Bad)
