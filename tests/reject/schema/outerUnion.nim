# id: outerUnion
# mode: check
# category: schema
# expect: deserialize cannot structurally traverse union Row; write a manual whole-value projection
import sersir, packed
type
  Header = object
    x: int
  Row {.union, serde.} = object
    header {.flatten.}: Header
    y: int
var d = reader([])
discard decode(d, Row)
