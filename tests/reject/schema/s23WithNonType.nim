# id: s23WithNonType
# mode: check
# category: schema
# expect: sersir: unsupported with expression on Row.n
import sersir, packed
type Row {.serialize.} = object
  n {.with(42).}: int
var w: PackedWriter
discard encode(w, Row(n: 1))
