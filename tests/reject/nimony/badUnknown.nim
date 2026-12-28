# id: badUnknown
# mode: check
# category: nimony
# expect: too few arguments
import sersir, packed
proc cb(model, key: string) = discard
type User {.serde(onUnknownKeys(cb)).} = object
  id: int
var r = reader(@[])
discard decode(r, User)
