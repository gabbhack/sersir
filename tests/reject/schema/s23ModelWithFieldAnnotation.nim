# id: s23ModelWithFieldAnnotation
# mode: check
# category: schema
# expect: sersir: model conversions exclude field annotations on Row
import sersir, packed
type
  C = object
  Row {.serde(with(C)).} = object
    a {.renamed("x").}: int
var w: PackedWriter
discard encode(w, Row(a: 1))
