# id: p24InheritPairedSkipIf
# mode: check
# category: schema
# expect: sersir: skipSerializeIf is not allowed in paired schema
import sersir, named
func isZero(x: int): bool = x == 0
type
  Base {.serde.} = object of RootObj
    n {.skipSerializeIf(isZero).}: int
  Derived {.serialize.} = object of Base
    m: int
var w: KeyWriter
discard encode(w, Derived(n: 1, m: 2))
