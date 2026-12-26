# id: s23FlattenWholeWith
# mode: check
# category: schema
# expect: sersir: cannot flatten a converted or custom-codec model on Row.part
import sersir, packed
type
  C = object
  Part {.serde(with(C)).} = object
    a: int
  Row {.serde.} = object
    part {.flatten.}: Part
var w: PackedWriter
discard encode(w, Row(part: Part(a: 1)))
