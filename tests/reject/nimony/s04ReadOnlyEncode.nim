# id: s04ReadOnlyEncode
# mode: check
# category: nimony
# expect: Type mismatch
import sersir, packed
type Model {.deserialize(renameAll(SnakeCase), denyUnknownFields).} = object
  userId*: int
var w: PackedWriter
discard encode(w, Model(userId: 1))
