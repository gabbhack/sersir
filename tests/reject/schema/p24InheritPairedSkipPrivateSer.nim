# id: p24InheritPairedSkipPrivateSer
# mode: check
# category: schema
# expect: sersir: skipPrivateSerializing is not allowed in paired schema
import sersir, named
type
  Base {.serde(skipPrivateSerializing).} = object of RootObj
    n: int
  Derived {.serialize.} = object of Base
    m: int
var w: KeyWriter
discard encode(w, Derived(n: 1, m: 2))
