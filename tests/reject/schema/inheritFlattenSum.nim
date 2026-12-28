# id: inheritFlattenSum
# mode: check
# category: schema
# expect: sersir: cannot structurally inherit from native sum base Base
import sersir, named
type
  Base {.serde.} = object of RootObj
    case
    of Start: a: int
    of End: b: int
  Child {.serde(flattenable, untagged).} = object of Base
    extra: int
  Host {.serde.} = object
    child {.flatten.}: Child
var r = script(@[], @[])
discard decode(r, Host)
