# id: privateSelector
# mode: check
# category: schema
# expect: sersir: cannot skip a discriminator
import sersir, packed
type Private {.serde(skipPrivate).} = object
  case kind: bool
  of true: x*: int
  else: discard
var input = reader(@[])
discard decode(input, Private)
