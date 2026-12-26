# id: pairRenameSerialize
# mode: check
# category: schema
# expect: sersir: renameSerialize is not allowed in paired schema Row.n
import sersir, named
type Row {.serde.} = object
  n {.renameSerialize("x").}: int
var w: KeyWriter
discard encode(w, Row(n: 1))
