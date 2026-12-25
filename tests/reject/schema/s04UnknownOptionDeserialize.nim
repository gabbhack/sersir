# id: s04UnknownOptionDeserialize
# mode: check
# category: schema
# expect: sersir: unknown option noSuchOption on Model
import sersir, packed
type Model {.deserialize(noSuchOption).} = object
  id: int
var r = reader(@[1'u8])
discard decode(r, Model)
