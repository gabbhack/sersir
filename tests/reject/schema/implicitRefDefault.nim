# id: implicitRefDefault
# mode: check
# category: schema
# expect: sersir: cannot implicitly default non-nil reference Row.user
import sersir, packed
type
  User {.serde.} = ref object
    id: int
  Row {.serde.} = object
    user {.defaultValue.}: User
var w: PackedWriter
discard encode(w, Row(user: User(id: 3)))
