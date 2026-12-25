# id: badUnknown
# mode: check
# category: nimony
# expect: cb("User",
import sersir, packed
proc cb(key: string) = discard
type User {.serde(onUnknownKeys(cb)).} = object
  id: int
var r = reader(@[])
discard decode(r, User)
