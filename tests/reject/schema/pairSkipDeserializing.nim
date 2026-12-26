# id: pairSkipDeserializing
# mode: check
# category: schema
# expect: sersir: skipDeserializing is not allowed in paired schema Row.n
import sersir, named
type Row {.serde.} = object
  n {.skipDeserializing.}: int
var r = script(@[], @[])
discard decode(r, Row)
