# id: writeOnlyReadPragma
# mode: check
# category: schema
# expect: sersir: skipDeserializing is read-only and not allowed in write-only schema Row.n
import sersir, named
type Row {.serialize.} = object
  n {.skipDeserializing.}: int
var w: KeyWriter
discard encode(w, Row(n: 1))
