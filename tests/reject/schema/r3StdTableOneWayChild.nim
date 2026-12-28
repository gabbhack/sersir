# id: r3StdTableOneWayChild
# mode: check
# category: schema
# expect: sersir: paired schema Envelope cannot structurally include write-only model OneWayChild at Envelope.data
import std/tables
import sersir, sersir/maps, packed
type
  OneWayChild {.serialize.} = object
    value*: int
  Envelope* {.serde.} = object
    data*: Table[string, OneWayChild]
var m = initTable[string, OneWayChild]()
m["k"] = OneWayChild(value: 7)
var w: PackedWriter
discard encode(w, Envelope(data: m))
