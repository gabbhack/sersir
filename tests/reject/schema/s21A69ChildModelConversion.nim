# id: s21A69ChildModelConversion
# mode: check
# category: schema
# expect: sersir: model conversions exclude record options
import sersir, named
func toInt(x: ConvChild): int = x.a
type
  ConvChild {.serialize(flattenable, into(toInt)).} = object
    a: int
  Host {.serialize.} = object
    child {.flatten.}: ConvChild
var w: KeyWriter
discard encode(w, Host(child: ConvChild(a: 1)))
