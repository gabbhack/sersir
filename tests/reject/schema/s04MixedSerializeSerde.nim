# id: s04MixedSerializeSerde
# mode: check
# category: schema
# expect: sersir: conflicting mode marker serde on Model
import sersir, packed
type Model {.serialize(serde).} = object
  id: int
var w: PackedWriter
discard encode(w, Model(id: 1))
