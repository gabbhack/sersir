# id: r3UserOptSerializeInPaired
# mode: check
# category: schema
# expect: sersir: paired schema Envelope cannot structurally include write-only model Opt at Envelope.data
import sersir, packed
type
  Opt[T] {.serialize.} = object
    value*: T
  Envelope* {.serde.} = object
    data*: Opt[int]
var w: PackedWriter
discard encode(w, Envelope(data: Opt[int](value: 7)))
