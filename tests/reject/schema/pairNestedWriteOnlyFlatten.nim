# id: pairNestedWriteOnlyFlatten
# mode: check
# category: schema
# expect: sersir: paired schema cannot flatten write-only model Part at Parent.part
import sersir, packed
type
  Part {.serialize.} = object
    id: int
  Parent {.serde.} = object
    part {.flatten.}: Part
var w: PackedWriter
discard encode(w, Parent(part: Part(id: 1)))
