# id: modelRefDefault
# mode: check
# category: schema
# expect: sersir: cannot implicitly default non-nil reference Row.user
import sersir, packed
type
  User {.serde.} = ref object
    id: int
  Row[T] {.serde(defaultValue).} = object
    user: T
var w: PackedWriter
discard encode(w, Row[User](user: User(id: 3)))
