# id: s23WithSkipped
# mode: check
# category: schema
# expect: sersir: with conflicts with skip annotations on Row.a
import sersir, packed
type
  C = object
  Row {.serde.} = object
    a {.with(C), skipped.}: int
var w: PackedWriter
discard encode(w, Row(a: 1))
