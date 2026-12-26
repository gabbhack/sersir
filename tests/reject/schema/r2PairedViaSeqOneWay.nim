# id: r2PairedViaSeqOneWay
# mode: check
# category: schema
# expect: sersir: paired schema Envelope cannot structurally include write-only model OneWay at Envelope.items
import sersir, packed
type
  OneWay {.serialize.} = object
    id*: int
  Envelope* {.serde.} = object
    items* {.via(seq[OneWay]).}: int
func toWire(x: int; w: typedesc[seq[OneWay]]): seq[OneWay] = @[OneWay(id: x)]
var w: PackedWriter
discard encode(w, Envelope(items: 1))
