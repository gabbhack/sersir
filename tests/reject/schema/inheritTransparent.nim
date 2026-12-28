# id: inheritTransparent
# mode: check
# category: schema
# expect: sersir: cannot structurally inherit from base Base with a whole-model codec or layout
import sersir, packed
type
  Base {.serde(transparent).} = object of RootObj
    a: int
  Child {.serde.} = object of Base
    b: int
var w: PackedWriter
discard encode(w, Child())
