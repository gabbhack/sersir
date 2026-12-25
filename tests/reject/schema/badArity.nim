# id: badArity
# mode: check
# category: schema
# expect: denyUnknownFields takes no arguments on User
import sersir, packed
type User {.serde(denyUnknownFields(1)).} = object
  id: int
var r = reader(@[])
discard decode(r, User)
