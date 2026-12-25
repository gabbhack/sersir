# id: s23FieldFlattenAndWith
# mode: check
# category: schema
# expect: sersir: flatten excludes other field annotations on Row.part
import sersir, packed
type
  C = object
  Part = object
    a: int
  Row {.serde.} = object
    part {.flatten, with(C).}: Part
var w: PackedWriter
discard encode(w, Row(part: Part(a: 1)))
