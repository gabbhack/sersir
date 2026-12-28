# id: skippedRefDefault
# mode: check
# category: schema
# expect: sersir: cannot implicitly default non-nil reference Row.user
import sersir, packed
type
  User = ref object
    id: int
  Alias = User
  Row {.serde.} = object
    user {.skipped.}: Alias
var w: PackedWriter
discard encode(w, Row(user: User(id: 3)))
