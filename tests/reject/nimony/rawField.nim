# id: rawField
# mode: check
# category: nimony
# expect: deserialize(ssReader, openArray)
import sersir, packed
type User {.serde.} = object
  name: openArray[char]
var r = reader(@[])
discard decode(r, User)
