# id: s21A50InaccessibleBase
# mode: check
# category: schema
# expect: sersir: cannot flatten private field
import sersir, named, flattenowner
type
  Child {.serde(flattenable).} = object of OpaqueBase
    x: int
  Host {.serde.} = object
    child {.flatten.}: Child
var r = script(@[], @[])
discard decode(r, Host)
