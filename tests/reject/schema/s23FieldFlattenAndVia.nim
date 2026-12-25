# id: s23FieldFlattenAndVia
# mode: check
# category: schema
# expect: sersir: flatten excludes other field annotations on Row.part
import sersir, packed
type
  Part = object
    a: int
  Row {.serde.} = object
    part {.flatten, via(int).}: Part
var w: PackedWriter
discard encode(w, Row(part: Part(a: 1)))
