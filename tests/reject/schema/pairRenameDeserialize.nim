# id: pairRenameDeserialize
# mode: check
# category: schema
# expect: sersir: renameDeserialize is not allowed in paired schema Row.n
import sersir, named
type Row {.serde.} = object
  n {.renameDeserialize("x").}: int
var r = script(@["x"], @[1])
discard decode(r, Row)
