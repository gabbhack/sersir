# id: s23ViaNonType
# mode: check
# category: schema
# expect: sersir: unsupported via expression on Row.n
# allow: undeclared identifier: 'toWire'
import sersir, packed
type Row {.serialize.} = object
  n {.via(42).}: int
var w: PackedWriter
discard encode(w, Row(n: 1))
