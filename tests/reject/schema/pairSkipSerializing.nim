# id: pairSkipSerializing
# mode: check
# category: schema
# expect: sersir: skipSerializing is not allowed in paired schema Row.n
import sersir, named
type Row {.serde.} = object
  n {.skipSerializing.}: int
var w: KeyWriter
discard encode(w, Row(n: 1))
