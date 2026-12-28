# id: r2PairedFieldViaOneWayWrite
# mode: check
# category: schema
# expect: sersir: paired schema Envelope cannot structurally include write-only model OneWay at Envelope.data
import sersir, packed
type
  OneWay {.serialize.} = object
    id*: int
  Envelope* {.serde.} = object
    data* {.via(OneWay).}: int
func toWire(x: int; w: typedesc[OneWay]): OneWay = OneWay(id: x)
var w: PackedWriter
discard encode(w, Envelope(data: 1))
