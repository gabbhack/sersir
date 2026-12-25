# id: twoHooks
# mode: check
# category: schema
# expect: sersir: deserWith conflicts
import sersir, packed
type User {.serde.} = object
  name {.deserWith(Full), deserializeWith(Partial).}: string
var input = reader(@[])
discard decode(input, User)
