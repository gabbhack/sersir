# id: s04DupDeserialize
# mode: check
# category: schema
# expect: sersir: duplicate owner marker deserialize on Model
import sersir, packed
type Model {.deserialize(deserialize).} = object
  id: int
var r = reader(@[1'u8])
discard decode(r, Model)
