# id: pairSkipPrivateSerializing
# mode: check
# category: schema
# expect: sersir: skipPrivateSerializing is not allowed in paired schema Row
import sersir, named
type Row {.serde(skipPrivateSerializing).} = object
  a*: int
  b: int
var w: KeyWriter
discard encode(w, Row(a: 1, b: 2))
