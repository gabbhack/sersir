# id: pairSkipPrivateDeserializing
# mode: check
# category: schema
# expect: sersir: skipPrivateDeserializing is not allowed in paired schema Row
import sersir, named
type Row {.serde(skipPrivateDeserializing).} = object
  a*: int
  b: int
var r = script(@["a"], @[1])
discard decode(r, Row)
