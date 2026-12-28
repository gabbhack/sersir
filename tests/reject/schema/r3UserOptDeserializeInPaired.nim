# id: r3UserOptDeserializeInPaired
# mode: check
# category: schema
# expect: sersir: paired schema Envelope cannot structurally include read-only model Opt at Envelope.data
import sersir, packed
type
  Opt[T] {.deserialize.} = object
    value*: T
  Envelope* {.serde.} = object
    data*: Opt[int]
var r = reader([7'u8])
discard decode(r, Envelope)
