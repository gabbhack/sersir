# id: invalidPredicate
# mode: check
# category: nimony
# expect: expected `bool` but got: int64
import sersir, named
proc cb(id: int): int = id
type User {.serialize.} = object
  id {.skipSerializeIf(cb).}: int
var w: KeyWriter
discard encode(w, User(id: 1))
