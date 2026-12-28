# id: r3UserTableDeserializeInPaired
# mode: check
# category: schema
# expect: sersir: paired schema Envelope cannot structurally include read-only model Table at Envelope.data
import sersir, packed
type
  Table[T] {.deserialize.} = object
    value*: T
  Envelope* {.serde.} = object
    data*: Table[int]
var r = reader([7'u8])
discard decode(r, Envelope)
