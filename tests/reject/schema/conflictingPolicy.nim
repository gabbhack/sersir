# id: conflictingPolicy
# mode: check
# category: schema
# expect: denyUnknownFields cannot be combined with onUnknownKeys
import sersir, packed
proc report(model, key: string) = discard
type Item {.serde(denyUnknownFields, onUnknownKeys(report)).} = object
  id: int
var input = reader(@[])
discard decode(input, Item)
