# id: s04DroppedSecondNotWrite
# mode: check
# category: nimony
# expect: Type mismatch
import sersir, packed
type Model {.deserialize, serialize.} = object
  id*: int
var w: PackedWriter
discard encode(w, Model(id: 1))
