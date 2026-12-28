# id: inheritBaseVia
# mode: check
# category: schema
# expect: sersir: cannot structurally inherit from converted base Base
import sersir, packed
type
  Base {.serde(via(int)).} = object of RootObj
    a: int
  Child {.serde.} = object of Base
    b: int
func toWire(x: Base; t: typedesc[int]): int = x.a + 100
var w: PackedWriter
discard encode(w, Child(a: 5, b: 7))
