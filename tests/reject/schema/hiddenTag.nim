# id: hiddenTag
# mode: check
# category: schema
# expect: sersir: cannot skip a discriminator
import sersir, packed
type Item {.serde.} = object
  case kind {.skipped.}: bool
  of true: i: int
  else: discard
var input = reader(@[])
discard decode(input, Item)
