# id: s04DroppedSecondNotWrite
# mode: check
# category: nimony
# expect: Model does not match constraint T
import sersir, packed
type Model {.deserialize, serialize.} = object
  id*: int
var w: PackedWriter
discard encode(w, Model(id: 1))
