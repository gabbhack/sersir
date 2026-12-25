# id: s25A95PositionalFlatUntaggedRead
# mode: check
# category: schema
# expect: sersir: this schema requires a named record format
import sersir, packed
type
  Target {.serde(flattenable, untagged).} = object
    case
    of A: a: int
    of B: b: string
  Host {.serde.} = object
    item {.flatten.}: Target
    text: string
var d = reader([])
discard decode(d, Host)
