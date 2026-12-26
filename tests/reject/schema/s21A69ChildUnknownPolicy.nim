# id: s21A69ChildUnknownPolicy
# mode: check
# category: schema
# expect: sersir: flattenable cannot declare its own unknown-key policy
import sersir, named
type
  StrictChild {.serde(flattenable, denyUnknownFields).} = object
    a: int
  Host {.serde.} = object
    child {.flatten.}: StrictChild
var r = script(@[], @[])
discard decode(r, Host)
