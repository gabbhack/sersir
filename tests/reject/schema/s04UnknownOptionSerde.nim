# id: s04UnknownOptionSerde
# mode: check
# category: schema
# expect: sersir: unknown option noSuchOption on Model
import sersir, packed
type Model {.serde(noSuchOption).} = object
  id: int
var w: PackedWriter
discard encode(w, Model(id: 1))
