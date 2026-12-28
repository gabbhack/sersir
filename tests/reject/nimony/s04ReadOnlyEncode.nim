# id: s04ReadOnlyEncode
# mode: check
# category: nimony
# expect: Model does not match constraint T
import sersir, packed
type Model {.deserialize(renameAll(SnakeCase), denyUnknownFields).} = object
  userId*: int
var w: PackedWriter
discard encode(w, Model(userId: 1))
