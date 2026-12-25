# id: proto4PositionalOmitNoneWrite
# mode: check
# category: schema
# expect: sersir: this schema requires a named record format
import sersir, packed, std/opt
type Row {.serde.} = object
  id: int
  age {.omitNone.}: Opt[int]
var w: PackedWriter
discard encode(w, Row(id: 1, age: some(25)))
