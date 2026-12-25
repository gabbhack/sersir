# id: emptyChoices
# mode: check
# category: schema
# expect: sersir: untagged has multiple empty branches
import sersir, packed
type Item {.serde.} = object
  case kind {.untagged.}: bool
  of true: discard
  else: discard
var input = reader(@[])
discard decode(input, Item)
