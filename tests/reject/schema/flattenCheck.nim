# id: flattenCheck
# mode: check
# category: schema
# expect: sersir: cannot flatten a validated model
import sersir, packed
type
  Base {.serde(validate(nonzero)).} = object of RootObj
    a: int
  Child = object of Base
    b: int
  Row {.serde.} = object
    child {.flatten.}: Child
proc nonzero(x: Base) {.raises: SerdeFailure.} =
  if x.a == 0: reject(invalidValue, "zero")
var d = reader([])
discard decode(d, Row)
