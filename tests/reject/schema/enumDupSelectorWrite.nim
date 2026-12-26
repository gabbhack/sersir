# id: enumDupSelectorWrite
# mode: check
# category: schema
# expect: sersir: duplicate enum string representation "item" on BadEnum (first, second); define an explicit enum codec
import sersir, packed
type
  BadEnum = enum
    first = "item"
    second = "item"
  Tagged {.serde.} = object
    case kind: BadEnum
    of first: a: int
    of second: b: int
var w: PackedWriter
discard encode(w, Tagged(kind: first, a: 1))
