# id: s04MixedDeserializeSerialize
# mode: check
# category: schema
# expect: sersir: conflicting mode marker serialize on Model
import sersir, packed
type Model {.deserialize(serialize).} = object
  id: int
var r = reader(@[1'u8])
discard decode(r, Model)
