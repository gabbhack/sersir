# id: s04MixedSerdeDeserialize
# mode: check
# category: schema
# expect: sersir: conflicting mode marker deserialize on Model
import sersir, packed
type Model {.serde(deserialize).} = object
  id: int
var w: PackedWriter
discard encode(w, Model(id: 1))
