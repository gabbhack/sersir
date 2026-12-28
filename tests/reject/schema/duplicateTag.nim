# id: duplicateTag
# mode: check
# category: schema
# expect: sersir: duplicate constructor name
import sersir, packed
type Item {.serde(renameAll(SnakeCase)).} = object
  case
  of VisitNow: i: int
  of Visit_Now: j: int
var input = reader(@[])
discard decode(input, Item)
