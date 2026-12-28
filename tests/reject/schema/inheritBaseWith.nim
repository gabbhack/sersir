# id: inheritBaseWith
# mode: check
# category: schema
# expect: sersir: cannot structurally inherit from base Base with a whole-model codec or layout
import sersir, packed
type
  Codec = object
  Base {.serde(with(Codec)).} = object of RootObj
    a: int
  Child {.serde.} = object of Base
    b: int
var r = reader([1'u8, 2])
discard decode(r, Child)
