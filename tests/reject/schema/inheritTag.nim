# id: inheritTag
# mode: check
# category: schema
# expect: sersir: cannot structurally inherit from base Base with a whole-model codec or layout
import sersir, named
type
  Base {.serde(tag("kind")).} = object of RootObj
    case
    of Start: a: int
    of End: b: int
  Child {.serde.} = object of Base
    extra: int
var r = script(@[], @[])
discard decode(r, Child)
