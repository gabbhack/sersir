# id: noDefault
# mode: check
# category: nimony
# expect: typedesc[openArray[char]]
import sersir, packed
type User {.serde.} = object
  name {.skipped.}: openArray[char]
var r = reader(@[])
discard decode(r, User)
