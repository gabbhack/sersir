# id: wrapperCase
# mode: check
# category: schema
# expect: transparent cannot be a variant
import sersir, packed
type Wrap {.serde(transparent).} = object
  case x: bool
  of true: i: int
  else: discard
var d = reader([])
discard decode(d, Wrap)
