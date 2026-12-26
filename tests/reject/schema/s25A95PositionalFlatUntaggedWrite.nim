# id: s25A95PositionalFlatUntaggedWrite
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
var w: PackedWriter
discard encode(w, Host(item: Target.A(a: 1), text: "hi"))
