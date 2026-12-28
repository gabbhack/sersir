# id: s21A69ChildModelConversion
# mode: check
# category: schema
# expect: sersir: whole-model with or via excludes record options
import sersir, named
func toWire(x: ConvChild; w: typedesc[int]): int = x.a
type
  ConvChild {.serialize(flattenable, via(int)).} = object
    a: int
  Host {.serialize.} = object
    child {.flatten.}: ConvChild
var w: KeyWriter
discard encode(w, Host(child: ConvChild(a: 1)))
