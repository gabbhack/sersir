# id: proto4PositionalSkipIfWrite
# mode: check
# category: schema
# expect: sersir: this schema requires a named record format
import sersir, packed
func zero(x: int): bool = x == 0
type Row {.serialize.} = object
  a {.skipSerializeIf(zero).}: int
var w: PackedWriter
discard encode(w, Row(a: 0))
