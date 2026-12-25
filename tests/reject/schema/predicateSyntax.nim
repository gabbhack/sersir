# id: predicateSyntax
# mode: check
# category: schema
# expect: sersir: unsupported skipSerializeIf expression on Row.n
import sersir, named
type Row {.serialize.} = object
  n {.skipSerializeIf(unknown()).}: int
var w: KeyWriter
discard encode(w, Row(n: 1))
