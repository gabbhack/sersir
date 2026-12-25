# id: ambiguousChoice
# mode: check
# category: schema
# expect: sersir: untagged needs one selector per branch
import sersir, packed
type
  K = enum a, b, c
  Item {.serde.} = object
    case kind {.untagged.}: K
    of a, b: i: int
    else: discard
var input = reader(@[])
discard decode(input, Item)
