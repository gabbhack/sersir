# id: r3UserTableSerializeInPaired
# mode: check
# category: schema
# expect: sersir: paired schema Envelope cannot structurally include write-only model Table at Envelope.data
import sersir, packed
type
  Table[T] {.serialize.} = object
    value*: T
  Envelope* {.serde.} = object
    data*: Table[int]
var w: PackedWriter
discard encode(w, Envelope(data: Table[int](value: 7)))
