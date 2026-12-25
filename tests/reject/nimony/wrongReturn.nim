# id: wrongReturn
# mode: check
# category: nimony
# expect: readId(ssReader)
import sersir, packed
proc readId(d: var PackedReader): string = "x"
type User {.deserialize.} = object
  id {.deserializeWith(readId).}: int
var r = reader(@[])
discard decode(r, User)
