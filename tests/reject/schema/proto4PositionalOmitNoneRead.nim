# id: proto4PositionalOmitNoneRead
# mode: check
# category: schema
# expect: sersir: this schema requires a named record format
import sersir, packed, std/opt
type Row {.serde.} = object
  id: int
  age {.omitNone.}: Opt[int]
var d = reader([1'u8, 1, 25])
discard decode(d, Row)
