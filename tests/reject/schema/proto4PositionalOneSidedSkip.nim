# id: proto4PositionalOneSidedSkip
# mode: check
# category: schema
# expect: sersir: this schema requires a named record format
import sersir, packed
type Row {.deserialize.} = object
  a {.skipDeserializing, defaultValue: 1.}: int
var d = reader([])
discard decode(d, Row)
