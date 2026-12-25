# id: s28A78ExplicitBaseBeforeNativeDerived
# mode: check
# category: schema
# expect: sersir: put the native sum before explicit case sections
import sersir, named
type
  Base {.serde, inheritable.} = object
    case flag: bool
    of true: x: int
    else: discard
  Derived {.serde.} = object of Base
    case
    of Alpha: a: int
    of Beta: discard
var r = script(@[], @[])
discard decode(r, Derived)
