# id: wrapperDefault
# mode: check
# category: schema
# expect: transparent input is never missing
import sersir, packed
type Wrap {.serde(transparent).} = object
  x {.defaultValue: 5.}: int
var d = reader([])
discard decode(d, Wrap)
