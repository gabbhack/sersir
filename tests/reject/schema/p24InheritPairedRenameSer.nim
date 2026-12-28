# id: p24InheritPairedRenameSer
# mode: check
# category: schema
# expect: sersir: renameSerialize is not allowed in paired schema
import sersir, named
type
  Base {.serde.} = object of RootObj
    n {.renameSerialize("x").}: int
  Derived {.serialize.} = object of Base
    m: int
var w: KeyWriter
discard encode(w, Derived(n: 1, m: 2))
