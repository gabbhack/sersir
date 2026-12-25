# id: badFallback
# mode: check
# category: nimony
# expect: ("unknown")
import sersir, packed
type User {.serde.} = object
  id {.defaultValue: "unknown".}: int
var r = reader(@[])
discard decode(r, User)
