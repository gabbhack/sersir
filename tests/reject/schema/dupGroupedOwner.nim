# id: dupGroupedOwner
# mode: check
# category: schema
# expect: sersir: conflicting mode marker serialize on User
import sersir, packed
type User {.serde(serialize).} = object
  id: int
var w: PackedWriter
discard encode(w, User(id: 1))
