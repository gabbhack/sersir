# id: strictWrapper
# mode: check
# category: schema
# expect: transparent has no keys
import sersir, packed
type Wrap {.serde(transparent, denyUnknownFields).} = object
  x: int
var d = reader([])
discard decode(d, Wrap)
