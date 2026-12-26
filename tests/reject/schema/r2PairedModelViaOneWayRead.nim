# id: r2PairedModelViaOneWayRead
# mode: check
# category: schema
# expect: sersir: paired schema Envelope cannot structurally include read-only model OneWay at Envelope
import sersir, packed
type
  OneWay {.deserialize.} = object
    id*: int
  Envelope* {.serde(via(OneWay)).} = object
    data*: int
func fromWire(x: OneWay; t: typedesc[Envelope]): Envelope = Envelope(data: x.id)
var r = reader([1'u8])
discard decode(r, Envelope)
