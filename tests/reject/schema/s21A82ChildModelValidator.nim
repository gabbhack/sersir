# id: s21A82ChildModelValidator
# mode: check
# category: schema
# expect: sersir: flattenable cannot declare a model validator
import sersir, named
proc checkChild(x: ValChild) {.raises: SerdeFailure.} = discard
type
  ValChild {.serde(flattenable, validate(checkChild)).} = object
    a: int
  Host {.serde.} = object
    child {.flatten.}: ValChild
var r = script(@[], @[])
discard decode(r, Host)
